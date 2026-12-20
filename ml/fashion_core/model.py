"""Core PyTorch / ONNX models and compact int8 embedding utilities."""

from __future__ import annotations

import base64
import hashlib
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

EMBED_DIM = 768

CATEGORY_TO_ID: dict[str, int] = {
    "top": 0,
    "pants": 1,
    "skirt": 2,
    "dress": 3,
    "outerwear": 4,
    "shoes": 5,
    "accessory": 6,
    "unknown": 7,
}
ID_TO_CATEGORY: dict[int, str] = {v: k for k, v in CATEGORY_TO_ID.items()}


def l2_normalize_np(vec: np.ndarray) -> np.ndarray:
    """L2-normalize a 1D or 2D numpy float32 array safely."""
    arr = np.asarray(vec, dtype=np.float32)
    norm = np.linalg.norm(arr, axis=-1, keepdims=True)
    return arr / np.maximum(norm, 1e-8)


def quantize_embedding_int8(vec: np.ndarray) -> tuple[str, float]:
    """Compress a 768-d float vector to ~1.02 KB (int8 base64 + scale)."""
    normed = l2_normalize_np(vec).reshape(-1)
    max_abs = float(np.max(np.abs(normed)))
    scale = max(max_abs / 127.0, 1e-8)
    q = np.clip(np.round(normed / scale), -127, 127).astype(np.int8)
    b64 = base64.b64encode(q.tobytes()).decode("ascii")
    return b64, float(scale)


def dequantize_embedding_int8(b64: str, scale: float, dim: int = EMBED_DIM) -> np.ndarray:
    """Restore a quantized int8 base64 embedding back to unit-norm float32."""
    raw = base64.b64decode(b64.encode("ascii"))
    q = np.frombuffer(raw, dtype=np.int8, count=dim).astype(np.float32)
    return l2_normalize_np(q * float(scale))


def fuse_image_text_embedding(
    image_vec: np.ndarray,
    text_vec: np.ndarray,
    image_weight: float = 0.75,
) -> np.ndarray:
    """Blend 75% visual + 25% normalized label embedding and L2-normalize."""
    img_n = l2_normalize_np(image_vec)
    txt_n = l2_normalize_np(text_vec)
    blended = image_weight * img_n + (1.0 - image_weight) * txt_n
    return l2_normalize_np(blended)


def deterministic_text_embedding(text: str, dim: int = EMBED_DIM) -> np.ndarray:
    """Lightweight deterministic surrogate embedding when FashionSigLIP weights are absent."""
    acc = np.zeros(dim, dtype=np.float32)
    tokens = [tok.strip(".,!?()[]{}:;\"'").lower() for tok in text.split() if tok.strip()]
    if not tokens:
        tokens = ["default"]
    for tok in tokens:
        digest = hashlib.sha256(tok.encode("utf-8")).digest()
        seed = int.from_bytes(digest[:8], "little")
        rng = np.random.default_rng(seed)
        acc += rng.standard_normal(dim, dtype=np.float32)
    return l2_normalize_np(acc)


class _EncoderBlock(nn.Module):
    """Pre-norm Transformer encoder block using pure tensor ops (100% ONNX-safe)."""

    def __init__(self, d_model: int, nhead: int, dim_feedforward: int, dropout: float) -> None:
        super().__init__()
        self.nhead = nhead
        self.head_dim = d_model // nhead
        self.scale = self.head_dim ** -0.5

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, d_model * 3)
        self.out_proj = nn.Linear(d_model, d_model)
        self.drop1 = nn.Dropout(dropout)

        self.norm2 = nn.LayerNorm(d_model)
        self.mlp = nn.Sequential(
            nn.Linear(d_model, dim_feedforward),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(dim_feedforward, d_model),
            nn.Dropout(dropout),
        )

    def forward(self, x: torch.Tensor, key_padding_bias: torch.Tensor) -> torch.Tensor:
        # key_padding_bias: (B, 1, 1, L) float with 0.0 for valid, -1e4 for padded
        h = self.norm1(x)
        bsz, seq_len, d_model = h.shape
        qkv = self.qkv(h).view(bsz, seq_len, 3, self.nhead, self.head_dim).permute(2, 0, 3, 1, 4)
        q, k, v = qkv[0], qkv[1], qkv[2]
        scores = torch.matmul(q, k.transpose(-2, -1)) * self.scale + key_padding_bias
        probs = F.softmax(scores, dim=-1)
        attn_out = torch.matmul(probs, v).transpose(1, 2).contiguous().view(bsz, seq_len, d_model)
        x = x + self.drop1(self.out_proj(attn_out))
        x = x + self.mlp(self.norm2(x))
        return x


class OutfitTransformer(nn.Module):
    """Set-based Transformer for Compatibility Prediction (CP) & Complementary Item Retrieval (CIR)."""

    def __init__(
        self,
        embed_dim: int = EMBED_DIM,
        d_model: int = 512,
        nhead: int = 8,
        num_layers: int = 4,
        dim_feedforward: int = 1024,
        num_categories: int = len(CATEGORY_TO_ID),
        dropout: float = 0.1,
    ) -> None:
        super().__init__()
        self.embed_dim = embed_dim
        self.d_model = d_model

        self.item_proj = nn.Linear(embed_dim, d_model)
        self.input_norm = nn.LayerNorm(d_model)
        self.category_emb = nn.Embedding(num_categories, d_model)

        self.cp_token = nn.Parameter(torch.zeros(1, 1, d_model))
        self.cir_token = nn.Parameter(torch.zeros(1, 1, d_model))

        self.layers = nn.ModuleList(
            [_EncoderBlock(d_model, nhead, dim_feedforward, dropout) for _ in range(num_layers)]
        )
        self.out_norm = nn.LayerNorm(d_model)

        self.cp_head = nn.Linear(d_model, 1)
        self.cir_head = nn.Linear(d_model, embed_dim)

        self._init_weights()

    def _init_weights(self) -> None:
        nn.init.normal_(self.cp_token, std=0.02)
        nn.init.normal_(self.cir_token, std=0.02)
        nn.init.normal_(self.category_emb.weight, std=0.02)
        for m in self.modules():
            if isinstance(m, nn.Linear):
                nn.init.xavier_uniform_(m.weight)
                if m.bias is not None:
                    nn.init.zeros_(m.bias)

    def _encode_sequence(self, seq: torch.Tensor, full_mask: torch.Tensor) -> torch.Tensor:
        # full_mask: (B, L) bool where True means padded
        key_padding_bias = full_mask.to(seq.dtype).unsqueeze(1).unsqueeze(2) * (-1e4)
        h = seq
        for layer in self.layers:
            h = layer(h, key_padding_bias)
        return self.out_norm(h)

    def _encode_items(self, item_embs: torch.Tensor, item_cats: torch.Tensor) -> torch.Tensor:
        # item_embs: (B, K, 768), item_cats: (B, K)
        x = self.input_norm(self.item_proj(item_embs))
        return x + self.category_emb(item_cats)

    def forward_cp(
        self,
        item_embs: torch.Tensor,
        item_cats: torch.Tensor,
        padding_mask: torch.Tensor,
    ) -> torch.Tensor:
        """Predict compatibility logits (B,) where padding_mask=True marks padded slots."""
        batch_size = item_embs.size(0)
        tokens = self._encode_items(item_embs, item_cats)  # (B, K, d_model)
        cp = self.cp_token.expand(batch_size, 1, self.d_model)
        seq = torch.cat([cp, tokens], dim=1)  # (B, 1 + K, d_model)

        cls_valid = torch.zeros((batch_size, 1), dtype=torch.bool, device=padding_mask.device)
        full_mask = torch.cat([cls_valid, padding_mask], dim=1)

        encoded = self._encode_sequence(seq, full_mask)
        return self.cp_head(encoded[:, 0, :]).squeeze(-1)  # (B,)

    def forward_cir(
        self,
        item_embs: torch.Tensor,
        item_cats: torch.Tensor,
        target_cat: torch.Tensor,
        padding_mask: torch.Tensor,
    ) -> torch.Tensor:
        """Generate unit-norm 768-d query vector (B, 768) for missing target_cat."""
        batch_size = item_embs.size(0)
        tokens = self._encode_items(item_embs, item_cats)
        cir = self.cir_token.expand(batch_size, 1, self.d_model) + self.category_emb(target_cat).unsqueeze(1)
        seq = torch.cat([cir, tokens], dim=1)

        cls_valid = torch.zeros((batch_size, 1), dtype=torch.bool, device=padding_mask.device)
        full_mask = torch.cat([cls_valid, padding_mask], dim=1)

        encoded = self._encode_sequence(seq, full_mask)
        query = self.cir_head(encoded[:, 0, :])
        return F.normalize(query, p=2, dim=-1)


class _CpExportWrapper(nn.Module):
    def __init__(self, core: OutfitTransformer) -> None:
        super().__init__()
        self.core = core

    def forward(
        self, item_embs: torch.Tensor, item_cats: torch.Tensor, padding_mask: torch.Tensor
    ) -> torch.Tensor:
        return self.core.forward_cp(item_embs, item_cats, padding_mask)


class _CirExportWrapper(nn.Module):
    def __init__(self, core: OutfitTransformer) -> None:
        super().__init__()
        self.core = core

    def forward(
        self,
        item_embs: torch.Tensor,
        item_cats: torch.Tensor,
        target_cat: torch.Tensor,
        padding_mask: torch.Tensor,
    ) -> torch.Tensor:
        return self.core.forward_cir(item_embs, item_cats, target_cat, padding_mask)


def export_outfit_transformer_onnx(
    model: OutfitTransformer,
    output_dir: Path,
    opset_version: int = 17,
) -> tuple[Path, Path]:
    """Export CP and CIR graphs to ONNX with dynamic batch & outfit length."""
    output_dir.mkdir(parents=True, exist_ok=True)
    model_cpu = model.to("cpu").eval()

    dummy_embs = torch.randn(2, 4, EMBED_DIM, dtype=torch.float32)
    dummy_cats = torch.tensor([[0, 1, 5, 4], [3, 5, 0, 0]], dtype=torch.long)
    dummy_mask = torch.tensor([[False, False, False, False], [False, False, True, True]], dtype=torch.bool)
    dummy_target = torch.tensor([4, 4], dtype=torch.long)

    cp_path = output_dir / "outfit_transformer_cp.onnx"
    cir_path = output_dir / "outfit_transformer_cir.onnx"

    torch.onnx.export(
        _CpExportWrapper(model_cpu).eval(),
        (dummy_embs, dummy_cats, dummy_mask),
        str(cp_path),
        export_params=True,
        opset_version=opset_version,
        do_constant_folding=True,
        input_names=["item_embs", "item_cats", "padding_mask"],
        output_names=["cp_logits"],
        dynamic_axes={
            "item_embs": {0: "batch", 1: "seq"},
            "item_cats": {0: "batch", 1: "seq"},
            "padding_mask": {0: "batch", 1: "seq"},
            "cp_logits": {0: "batch"},
        },
        dynamo=False,
    )

    torch.onnx.export(
        _CirExportWrapper(model_cpu).eval(),
        (dummy_embs, dummy_cats, dummy_target, dummy_mask),
        str(cir_path),
        export_params=True,
        opset_version=opset_version,
        do_constant_folding=True,
        input_names=["item_embs", "item_cats", "target_cat", "padding_mask"],
        output_names=["cir_query"],
        dynamic_axes={
            "item_embs": {0: "batch", 1: "seq"},
            "item_cats": {0: "batch", 1: "seq"},
            "target_cat": {0: "batch"},
            "padding_mask": {0: "batch", 1: "seq"},
            "cir_query": {0: "batch"},
        },
        dynamo=False,
    )
    return cp_path, cir_path


class OutfitScorerAdapter:
    """Seam between the recommendation engine and trained ONNX/PyTorch weights (or heuristic fallback)."""

    def __init__(self, artifacts_dir: Path | None = None) -> None:
        self.artifacts_dir = artifacts_dir or (Path(__file__).resolve().parents[1] / "artifacts")
        self.cp_session = None
        self.cir_session = None
        self.pt_model: OutfitTransformer | None = None
        self.backend_mode = "heuristic_fallback"
        self._load_available_weights()

    def _load_available_weights(self) -> None:
        cp_onnx = self.artifacts_dir / "outfit_transformer_cp.onnx"
        cir_onnx = self.artifacts_dir / "outfit_transformer_cir.onnx"
        best_pt = self.artifacts_dir / "outfit_transformer_best.pt"

        if cp_onnx.exists() and cir_onnx.exists():
            try:
                import onnxruntime as ort

                self.cp_session = ort.InferenceSession(str(cp_onnx), providers=["CPUExecutionProvider"])
                self.cir_session = ort.InferenceSession(str(cir_onnx), providers=["CPUExecutionProvider"])
                self.backend_mode = "trained_onnx"
                return
            except Exception:
                self.cp_session = None
                self.cir_session = None

        if best_pt.exists():
            try:
                ckpt = torch.load(best_pt, map_location="cpu", weights_only=True)
                state_dict = ckpt["model_state_dict"] if isinstance(ckpt, dict) and "model_state_dict" in ckpt else ckpt
                model = OutfitTransformer()
                model.load_state_dict(state_dict)
                model.eval()
                self.pt_model = model
                self.backend_mode = "trained_pt"
            except Exception:
                self.pt_model = None

    def score_compatibility_batch(
        self,
        embs_list: list[np.ndarray],
        cats_list: list[list[int]],
        temperature: float = 3.0,
    ) -> list[float] | None:
        """Return temperature-scaled CP probabilities in [0, 1] when trained weights are loaded; None in fallback mode."""
        if self.backend_mode == "heuristic_fallback" or not embs_list:
            return None

        temp = max(float(temperature), 0.5)
        batch_size = len(embs_list)
        max_len = max(len(c) for c in cats_list)
        item_embs = np.zeros((batch_size, max_len, EMBED_DIM), dtype=np.float32)
        item_cats = np.zeros((batch_size, max_len), dtype=np.int64)
        padding_mask = np.ones((batch_size, max_len), dtype=bool)

        for i, (emb, cats) in enumerate(zip(embs_list, cats_list)):
            k = len(cats)
            item_embs[i, :k] = emb
            item_cats[i, :k] = cats
            padding_mask[i, :k] = False

        if self.cp_session is not None:
            logits = self.cp_session.run(
                ["cp_logits"],
                {
                    "item_embs": item_embs,
                    "item_cats": item_cats,
                    "padding_mask": padding_mask,
                },
            )[0]
            probs = 1.0 / (1.0 + np.exp(-logits / temp))
            return [float(x) for x in probs]

        assert self.pt_model is not None
        with torch.no_grad():
            logits = self.pt_model.forward_cp(
                torch.from_numpy(item_embs),
                torch.from_numpy(item_cats),
                torch.from_numpy(padding_mask),
            )
            probs = torch.sigmoid(logits / temp).cpu().numpy()
        return [float(x) for x in probs]

    def query_complementary(
        self,
        item_embs: np.ndarray,
        item_cats: list[int],
        target_cat_id: int,
    ) -> np.ndarray | None:
        """Generate a 768-d CIR query vector if trained weights are available."""
        if self.backend_mode == "heuristic_fallback" or len(item_cats) == 0:
            return None

        embs_b = item_embs[np.newaxis, :, :].astype(np.float32)
        cats_b = np.array([item_cats], dtype=np.int64)
        mask_b = np.zeros((1, len(item_cats)), dtype=bool)
        target_b = np.array([target_cat_id], dtype=np.int64)

        if self.cir_session is not None:
            out = self.cir_session.run(
                ["cir_query"],
                {
                    "item_embs": embs_b,
                    "item_cats": cats_b,
                    "target_cat": target_b,
                    "padding_mask": mask_b,
                },
            )[0]
            return l2_normalize_np(out[0])

        assert self.pt_model is not None
        with torch.no_grad():
            out = self.pt_model.forward_cir(
                torch.from_numpy(embs_b),
                torch.from_numpy(cats_b),
                torch.from_numpy(target_b),
                torch.from_numpy(mask_b),
            )
            return l2_normalize_np(out[0].cpu().numpy())
