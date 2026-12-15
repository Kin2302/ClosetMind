"""Marqo-FashionSigLIP 75/25 embedder with strict SSRF-safe image loading and surrogate test mode."""

from __future__ import annotations

import base64
import binascii
import hashlib
import io
import ipaddress
import os
import socket
import threading
from collections import OrderedDict
from typing import Literal
from urllib.parse import urlparse

import httpx
import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError

from .model import EMBED_DIM, deterministic_text_embedding, fuse_image_text_embedding, l2_normalize_np

ALLOWED_IMAGE_HOSTS: frozenset[str] = frozenset({"res.cloudinary.com"})
MAX_IMAGE_BYTES = 5 * 1024 * 1024
MAX_IMAGE_PIXELS = 25_000_000
IMAGE_TIMEOUT_SECONDS = 8.0
_MAX_BASE64_CHARS = ((MAX_IMAGE_BYTES + 2) // 3) * 4 + 128
_TEXT_CACHE_MAX = 512

Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS


def _validate_cloudinary_url(image_url: str) -> str:
    """Allow only HTTPS URLs on res.cloudinary.com that resolve to public IP addresses."""
    url = image_url.strip()
    parsed = urlparse(url)
    host = (parsed.hostname or "").lower()
    if parsed.scheme != "https" or host not in ALLOWED_IMAGE_HOSTS:
        raise ValueError("Chỉ chấp nhận đường dẫn ảnh HTTPS từ Cloudinary hợp lệ.")
    if parsed.username is not None or parsed.password is not None or parsed.port is not None:
        raise ValueError("Đường dẫn ảnh không được chứa thông tin đăng nhập hoặc cổng tùy chỉnh.")

    try:
        addr_infos = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise ValueError("Không thể phân giải địa chỉ máy chủ ảnh.") from exc

    if not addr_infos:
        raise ValueError("Không tìm thấy địa chỉ máy chủ ảnh hợp lệ.")

    for info in addr_infos:
        raw_ip = info[4][0].split("%", 1)[0]
        ip = ipaddress.ip_address(raw_ip)
        if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_multicast or ip.is_reserved or ip.is_unspecified:
            raise ValueError("Địa chỉ máy chủ ảnh không hợp lệ (bị chặn theo chính sách an toàn).")

    return url


def _fetch_cloudinary_bytes(url: str) -> bytes:
    """Fetch bounded image bytes from Cloudinary without following redirects."""
    try:
        with httpx.Client(follow_redirects=False, timeout=IMAGE_TIMEOUT_SECONDS) as client:
            with client.stream("GET", url) as resp:
                if resp.status_code != 200:
                    raise ValueError("Không tải được ảnh hợp lệ từ Cloudinary.")
                chunks: list[bytes] = []
                total = 0
                for chunk in resp.iter_bytes():
                    total += len(chunk)
                    if total > MAX_IMAGE_BYTES:
                        raise ValueError("Ảnh vượt quá giới hạn 5 MiB.")
                    chunks.append(chunk)
                return b"".join(chunks)
    except httpx.HTTPError as exc:
        raise ValueError("Lỗi kết nối khi tải ảnh từ Cloudinary.") from exc


def _decode_base64_bytes(image_base64: str) -> bytes:
    """Strictly decode base64 image payload with size guard."""
    payload = image_base64.strip()
    if payload.startswith("data:"):
        _, _, payload = payload.partition(",")
    if not payload or len(payload) > _MAX_BASE64_CHARS:
        raise ValueError("Dữ liệu ảnh base64 trống hoặc vượt quá giới hạn 5 MiB.")
    try:
        raw = base64.b64decode(payload, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise ValueError("Dữ liệu ảnh base64 không đúng định dạng.") from exc
    if not raw or len(raw) > MAX_IMAGE_BYTES:
        raise ValueError("Ảnh vượt quá giới hạn 5 MiB.")
    return raw


def _decode_rgb_image(raw_bytes: bytes) -> Image.Image:
    """Verify and decode image bytes into an RGB Pillow image safely."""
    try:
        with Image.open(io.BytesIO(raw_bytes)) as probe:
            probe.verify()
        with Image.open(io.BytesIO(raw_bytes)) as img:
            if img.width <= 0 or img.height <= 0 or img.width * img.height > MAX_IMAGE_PIXELS:
                raise ValueError("Kích thước ảnh vượt quá giới hạn cho phép.")
            rgb = ImageOps.exif_transpose(img).convert("RGB")
            return rgb
    except ValueError:
        raise
    except (UnidentifiedImageError, Image.DecompressionBombError, OSError) as exc:
        raise ValueError("Dữ liệu ảnh không hợp lệ hoặc bị hỏng.") from exc


class SigLipEmbedderAdapter:
    """Lazy-loading Marqo-FashionSigLIP adapter with LRU text cache and surrogate mode for fast tests."""

    def __init__(self, mode: str | None = None) -> None:
        resolved = (mode or os.getenv("CLOSETMIND_EMBEDDER_MODE", "auto")).strip().lower()
        if resolved not in ("auto", "siglip", "surrogate"):
            resolved = "auto"
        self._requested_mode = resolved
        self._lock = threading.Lock()
        self._model = None
        self._preprocess = None
        self._tokenizer = None
        self._load_attempted = False
        self._active_surrogate = resolved == "surrogate"
        self._text_cache: OrderedDict[str, np.ndarray] = OrderedDict()

    @property
    def backend_mode(self) -> str:
        if self._active_surrogate:
            return "surrogate"
        if self._model is None and self._requested_mode in ("auto", "siglip"):
            self._ensure_loaded()
        return "surrogate" if self._active_surrogate else "marqo_fashionsiglip"

    def _ensure_loaded(self) -> None:
        if self._active_surrogate or self._model is not None:
            return
        with self._lock:
            if self._active_surrogate or self._model is not None:
                return
            if self._load_attempted:
                return
            self._load_attempted = True
            try:
                import open_clip

                model, _, preprocess_val = open_clip.create_model_and_transforms("hf-hub:Marqo/marqo-fashionSigLIP")
                tokenizer = open_clip.get_tokenizer("hf-hub:Marqo/marqo-fashionSigLIP")
                self._model = model.eval()
                self._preprocess = preprocess_val
                self._tokenizer = tokenizer
            except Exception as exc:
                if self._requested_mode == "siglip":
                    raise RuntimeError(f"Không thể khởi tạo Marqo-FashionSigLIP: {exc}") from exc
                self._active_surrogate = True

    def embed_text(self, text: str) -> np.ndarray:
        """Return unit-norm 768-d text embedding with LRU cache."""
        key = text.strip() or "clean balanced everyday outfit"
        with self._lock:
            cached = self._text_cache.get(key)
            if cached is not None:
                self._text_cache.move_to_end(key)
                return cached

        self._ensure_loaded()
        if self._active_surrogate or self._model is None:
            vec = deterministic_text_embedding(key, dim=EMBED_DIM)
        else:
            import torch
            import torch.nn.functional as F

            tokens = self._tokenizer([key])
            with torch.no_grad():
                feats = F.normalize(self._model.encode_text(tokens), p=2, dim=-1)
                vec = l2_normalize_np(feats.squeeze(0).cpu().numpy())

        with self._lock:
            self._text_cache[key] = vec
            if len(self._text_cache) > _TEXT_CACHE_MAX:
                self._text_cache.popitem(last=False)
        return vec

    def _embed_image(self, image: Image.Image) -> np.ndarray:
        self._ensure_loaded()
        if self._active_surrogate or self._model is None:
            digest = hashlib.sha256(image.resize((32, 32)).tobytes()).hexdigest()
            return deterministic_text_embedding(f"img::{image.size[0]}x{image.size[1]}::{digest}", dim=EMBED_DIM)

        import torch
        import torch.nn.functional as F

        tensor = self._preprocess(image).unsqueeze(0)
        with torch.no_grad():
            feats = F.normalize(self._model.encode_image(tensor), p=2, dim=-1)
            return l2_normalize_np(feats.squeeze(0).cpu().numpy())

    def embed_garment(
        self,
        image_url: str | None,
        image_base64: str | None,
        en_label: str,
    ) -> tuple[np.ndarray, Literal["image_text_75_25", "text_only_100"]]:
        """Compute 75/25 image+text vector, or 100% text vector when no image is supplied."""
        clean_url = image_url.strip() if image_url else None
        clean_b64 = image_base64.strip() if image_base64 else None
        txt_vec = self.embed_text(en_label)

        if not clean_url and not clean_b64:
            return txt_vec, "text_only_100"

        if clean_b64:
            raw_bytes = _decode_base64_bytes(clean_b64)
        else:
            assert clean_url is not None
            validated_url = _validate_cloudinary_url(clean_url)
            raw_bytes = _fetch_cloudinary_bytes(validated_url)

        rgb_img = _decode_rgb_image(raw_bytes)
        img_vec = self._embed_image(rgb_img)
        fused = fuse_image_text_embedding(img_vec, txt_vec, image_weight=0.75)
        return fused, "image_text_75_25"
