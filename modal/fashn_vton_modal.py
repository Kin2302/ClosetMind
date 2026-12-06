"""
ClosetMind v2 — Modal Serverless GPU Endpoint for FASHN VTON 1.5.

Cost & Security Design:
- Runs on Modal Free Tier ($30/month credit) with scale-to-zero (`scaledown_window=90`).
- Model weights are cached once in a persistent Modal Volume (`closetmind-fashn-weights`).
- Protected by Bearer token authentication via Modal Secret (`closetmind-tryon-secret`,
  key `TRYON_API_SECRET`). Never expose this endpoint publicly without authentication.
- Processes user photos strictly in-memory; never writes user images to disk or Volume.

One-time deployment steps (run manually only after confirmation):
    modal secret create closetmind-tryon-secret TRYON_API_SECRET="<strong-32+-char-secret>"
    modal deploy modal/fashn_vton_modal.py
"""

from __future__ import annotations

import hmac
import io
import os
import subprocess
import sys
from pathlib import Path

import modal

APP_NAME = "closetmind-fashn-vton"
REPO_DIR = Path("/opt/fashn-vton-1.5")
WEIGHTS_DIR = Path("/weights/fashn-vton-1.5")
HF_CACHE_DIR = Path("/weights/hf_cache")
MAX_IMAGE_BYTES = 8 * 1024 * 1024
MAX_IMAGE_DIMENSION = 4096
MAX_IMAGE_PIXELS = 16_000_000
MAX_INFERENCE_DIMENSION = 2048
FASHN_REPO_COMMIT = "7c0f10af3f91ad4048fe9729c470a13ef905d25a"
ALLOWED_CATEGORIES = {"tops", "bottoms", "one-pieces"}
ALLOWED_PHOTO_TYPES = {"model", "flat-lay"}

app = modal.App(APP_NAME)
weights_volume = modal.Volume.from_name("closetmind-fashn-weights", create_if_missing=True)
tryon_secret = modal.Secret.from_name("closetmind-tryon-secret")

image = (
    modal.Image.debian_slim(python_version="3.11")
    .apt_install("git", "libgl1", "libglib2.0-0")
    .pip_install(
        "fastapi[standard]>=0.115.0,<1.0",
        "python-multipart>=0.0.12,<1.0",
        "pillow>=10.4.0,<12.0",
        "torch>=2.4.0,<3.0",
        "torchvision>=0.19.0,<1.0",
        "huggingface_hub>=0.25.0,<1.0",
    )
    .run_commands(
        f"mkdir -p {REPO_DIR.as_posix()} && git -C {REPO_DIR.as_posix()} init && git -C {REPO_DIR.as_posix()} remote add origin https://github.com/fashn-AI/fashn-vton-1.5.git && git -C {REPO_DIR.as_posix()} fetch --depth 1 origin {FASHN_REPO_COMMIT} && git -C {REPO_DIR.as_posix()} checkout FETCH_HEAD && pip install --no-cache-dir -e {REPO_DIR.as_posix()}"
    )
    .env({"HF_HOME": HF_CACHE_DIR.as_posix()})
)


@app.cls(
    image=image,
    gpu="L4",
    max_containers=1,
    scaledown_window=90,
    timeout=180,
    volumes={"/weights": weights_volume},
    secrets=[tryon_secret],
)
class FashnVtonService:
    @modal.enter()
    def load_model(self) -> None:
        from fashn_vton import TryOnPipeline

        HF_CACHE_DIR.mkdir(parents=True, exist_ok=True)
        WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)

        required_files = [
            WEIGHTS_DIR / "model.safetensors",
            WEIGHTS_DIR / "dwpose" / "yolox_l.onnx",
            WEIGHTS_DIR / "dwpose" / "dw-ll_ucoco_384.onnx",
        ]
        volume_dirty = False
        if not all(path.exists() for path in required_files):
            subprocess.run(
                [
                    sys.executable,
                    str(REPO_DIR / "scripts" / "download_weights.py"),
                    "--weights-dir",
                    str(WEIGHTS_DIR),
                ],
                check=True,
            )
            volume_dirty = True

        hf_was_empty = not any(HF_CACHE_DIR.iterdir())
        self.pipeline = TryOnPipeline(weights_dir=str(WEIGHTS_DIR))
        if volume_dirty or hf_was_empty:
            weights_volume.commit()

    @staticmethod
    def _verify_bearer(request) -> None:
        from fastapi import HTTPException

        expected_secret = os.environ.get("TRYON_API_SECRET", "")
        auth_header = request.headers.get("authorization", "")
        if not expected_secret or not auth_header.startswith("Bearer "):
            raise HTTPException(status_code=401, detail="Unauthorized")
        provided_secret = auth_header[7:]
        if not hmac.compare_digest(provided_secret, expected_secret):
            raise HTTPException(status_code=401, detail="Unauthorized")

    @staticmethod
    async def _read_image(upload, field_name: str):
        from fastapi import HTTPException
        from PIL import Image

        if upload is None:
            raise HTTPException(status_code=400, detail=f"Missing {field_name}")
        raw = await upload.read(MAX_IMAGE_BYTES + 1)
        if not raw:
            raise HTTPException(status_code=400, detail=f"Empty {field_name}")
        if len(raw) > MAX_IMAGE_BYTES:
            raise HTTPException(status_code=413, detail="Image exceeds 8 MB limit")
        Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
        try:
            with Image.open(io.BytesIO(raw)) as opened:
                if (
                    opened.width <= 0
                    or opened.height <= 0
                    or opened.width > MAX_IMAGE_DIMENSION
                    or opened.height > MAX_IMAGE_DIMENSION
                    or opened.width * opened.height > MAX_IMAGE_PIXELS
                ):
                    raise HTTPException(
                        status_code=400,
                        detail="Image dimensions exceed 4096px or 16 MP limit",
                    )
                img = opened.convert("RGB")
            img.thumbnail((MAX_INFERENCE_DIMENSION, MAX_INFERENCE_DIMENSION))
            return img
        except HTTPException:
            raise
        except Exception as exc:
            raise HTTPException(status_code=400, detail="Invalid image format") from exc

    @modal.fastapi_endpoint(method="POST")
    async def try_on(self, request):
        from fastapi import HTTPException
        from fastapi.responses import Response

        self._verify_bearer(request)

        form = await request.form()
        category = str(form.get("category", "")).strip()
        garment_photo_type = str(form.get("garment_photo_type", "model")).strip()

        if category not in ALLOWED_CATEGORIES:
            raise HTTPException(status_code=400, detail="Invalid category")
        if garment_photo_type not in ALLOWED_PHOTO_TYPES:
            raise HTTPException(status_code=400, detail="Invalid garment_photo_type")

        person_img = await self._read_image(form.get("person_image"), "person_image")
        garment_img = await self._read_image(form.get("garment_image"), "garment_image")

        result = self.pipeline(
            person_image=person_img,
            garment_image=garment_img,
            category=category,
            garment_photo_type=garment_photo_type,
            num_timesteps=30,
            guidance_scale=1.5,
            seed=42,
        )
        output_image = result.images[0]
        buffer = io.BytesIO()
        output_image.save(buffer, format="PNG")
        return Response(
            content=buffer.getvalue(),
            media_type="image/png",
            headers={"Cache-Control": "no-store"},
        )

    @modal.fastapi_endpoint(method="POST")
    async def try_on_chain(self, request):
        """Chained 1-to-2 garment try-on inside a single L4 container."""
        from fastapi import HTTPException
        from fastapi.responses import Response

        self._verify_bearer(request)

        form = await request.form()
        category_1 = str(form.get("category_1", "")).strip()
        photo_type_1 = str(form.get("garment_photo_type_1", "flat-lay")).strip()
        if category_1 not in ALLOWED_CATEGORIES:
            raise HTTPException(status_code=400, detail="Invalid category_1")
        if photo_type_1 not in ALLOWED_PHOTO_TYPES:
            raise HTTPException(status_code=400, detail="Invalid garment_photo_type_1")

        person_img = await self._read_image(form.get("person_image"), "person_image")
        garment_1 = await self._read_image(form.get("garment_1"), "garment_1")

        garment_2_upload = form.get("garment_2")
        garment_2 = None
        category_2 = ""
        photo_type_2 = "flat-lay"
        if garment_2_upload is not None:
            category_2 = str(form.get("category_2", "")).strip()
            photo_type_2 = str(form.get("garment_photo_type_2", "flat-lay")).strip()
            if category_2 not in ALLOWED_CATEGORIES:
                raise HTTPException(status_code=400, detail="Invalid category_2")
            if photo_type_2 not in ALLOWED_PHOTO_TYPES:
                raise HTTPException(status_code=400, detail="Invalid garment_photo_type_2")
            garment_2 = await self._read_image(garment_2_upload, "garment_2")

        current_person = self.pipeline(
            person_image=person_img,
            garment_image=garment_1,
            category=category_1,
            garment_photo_type=photo_type_1,
            num_timesteps=30,
            guidance_scale=1.5,
            seed=42,
        ).images[0]

        if garment_2 is not None:
            current_person = self.pipeline(
                person_image=current_person,
                garment_image=garment_2,
                category=category_2,
                garment_photo_type=photo_type_2,
                num_timesteps=30,
                guidance_scale=1.5,
                seed=42,
            ).images[0]

        buffer = io.BytesIO()
        current_person.save(buffer, format="PNG")
        return Response(
            content=buffer.getvalue(),
            media_type="image/png",
            headers={"Cache-Control": "no-store"},
        )
