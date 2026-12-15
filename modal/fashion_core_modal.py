"""Modal Serverless deployment for ClosetMind Fashion AI Core (Marqo-FashionSigLIP + OutfitTransformer ONNX)."""

from __future__ import annotations

import os
from pathlib import Path
import sys

import modal

APP_NAME = "closetmind-fashion-core"
VOLUME_NAME = "closetmind-fashion-core-weights"
SECRET_NAME = "closetmind-fashion-ai-secret"

# CPU-first to benchmark cost/latency; switch to "T4" if warm latency is too slow.
MODAL_GPU: str | None = None

ROOT_DIR = Path(__file__).resolve().parent.parent
FASHION_CORE_DIR = ROOT_DIR / "ml" / "fashion_core"

image = (
    modal.Image.debian_slim(python_version="3.11")
    .pip_install(
        "numpy>=1.26,<3.0",
        "pydantic>=2.6,<3.0",
        "fastapi>=0.115,<1.0",
        "uvicorn[standard]>=0.30,<1.0",
        "pillow>=10.0,<12.0",
        "onnxruntime>=1.18,<2.0",
        "open_clip_torch>=2.26",
        "transformers>=4.40",
        "httpx>=0.27,<1.0",
    )
    .env(
        {
            "HF_HOME": "/weights/hf_cache",
            "TORCH_HOME": "/weights/torch_cache",
            "CLOSETMIND_EMBED_MODE": "siglip",
            "OMP_NUM_THREADS": "4",
            "PYTHONPATH": "/root",
        }
    )
    .add_local_dir(str(FASHION_CORE_DIR), remote_path="/root/fashion_core")
)

app = modal.App(APP_NAME)
weights_volume = modal.Volume.from_name(VOLUME_NAME, create_if_missing=True)
ai_secret = modal.Secret.from_name(SECRET_NAME)


@app.cls(
    image=image,
    gpu=MODAL_GPU,
    cpu=4.0,
    memory=8192,
    volumes={"/weights": weights_volume},
    secrets=[ai_secret],
    scaledown_window=120,
    timeout=180,
)
class FashionCoreService:
    """Hosts OutfitTransformer ONNX scorer and Marqo-FashionSigLIP embedder."""

    @modal.enter()
    def load_models(self) -> None:
        if "/root" not in sys.path:
            sys.path.insert(0, "/root")

        from fashion_core.embedder import SigLipEmbedderAdapter
        from fashion_core.model import OutfitScorerAdapter

        hf_cache = Path("/weights/hf_cache")
        hf_was_empty = not hf_cache.exists() or not any(hf_cache.iterdir())

        onnx_dir = Path("/weights/onnx")
        self.scorer = OutfitScorerAdapter(artifacts_dir=onnx_dir)
        self.embedder = SigLipEmbedderAdapter(mode="siglip")
        # Force lazy model load & cache download during container startup.
        self.embedder.embed_text("white cotton t-shirt")

        if hf_was_empty:
            weights_volume.commit()

    @modal.asgi_app()
    def web(self):
        if "/root" not in sys.path:
            sys.path.insert(0, "/root")

        from fashion_core.server import create_app

        return create_app(scorer=self.scorer, embedder=self.embedder)
