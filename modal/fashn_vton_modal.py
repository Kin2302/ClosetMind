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
from pathlib import Path

import modal

APP_NAME = "closetmind-fashn-vton"
WEIGHTS_DIR = Path("/weights/fashn-vton-1.5")
MAX_IMAGE_BYTES = 8 * 1024 * 1024
ALLOWED_CATEGORIES = {"tops", "bottoms", "one-pieces"}
ALLOWED_PHOTO_TYPES = {"model", "flat-lay"}

app = modal.App(APP_NAME)
weights_volume = modal.Volume.from_name("closetmind-fashn-weights", create_if_missing=True)
tryon_secret = modal.Secret.from_name("closetmind-tryon-secret")

image = (
    modal.Image.debian_slim(python_version="3.11")
    .apt_install("git", "libgl1", "libglib2.0-0")
    .pip_install(
        "fastapi[standard]>=0.115.0",
        "python-multipart>=0.0.12",
        "pillow>=10.4.0",
        "torch>=2.4.0",
        "torchvision>=0.19.0",
        "huggingface_hub>=0.25.0",
        "git+https://github.com/fashn-AI/fashn-vton-1.5.git",
    )
)


@app.cls(
    image=image,
    gpu="L4",
    scaledown_window=90,
    timeout=180,
    volumes={"/weights": weights_volume},
    secrets=[tryon_secret],
)
class FashnVtonService:
    @modal.enter()
    def load_model(self) -> None:
        from fashn_vton import TryOnPipeline
        from huggingface_hub import snapshot_download

        if not (WEIGHTS_DIR / "model.safetensors").exists():
            WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)
            snapshot_download(
                repo_id="fashn-ai/fashn-vton-1.5",
                local_dir=str(WEIGHTS_DIR),
                local_dir_use_symlinks=False,
            )
            weights_volume.commit()

        self.pipeline = TryOnPipeline(weights_dir=str(WEIGHTS_DIR))

    @modal.fastapi_endpoint(method="POST")
    async def try_on(self, request):
        from fastapi import HTTPException
        from fastapi.responses import Response
        from PIL import Image

        expected_secret = os.environ.get("TRYON_API_SECRET", "")
        auth_header = request.headers.get("authorization", "")
        if not expected_secret or not auth_header.startswith("Bearer "):
            raise HTTPException(status_code=401, detail="Unauthorized")
        provided_secret = auth_header[7:]
        if not hmac.compare_digest(provided_secret, expected_secret):
            raise HTTPException(status_code=401, detail="Unauthorized")

        form = await request.form()
        person_file = form.get("person_image")
        garment_file = form.get("garment_image")
        category = str(form.get("category", "")).strip()
        garment_photo_type = str(form.get("garment_photo_type", "model")).strip()

        if person_file is None or garment_file is None:
            raise HTTPException(status_code=400, detail="Missing input images")
        if category not in ALLOWED_CATEGORIES:
            raise HTTPException(status_code=400, detail="Invalid category")
        if garment_photo_type not in ALLOWED_PHOTO_TYPES:
            raise HTTPException(status_code=400, detail="Invalid garment_photo_type")

        person_bytes = await person_file.read(MAX_IMAGE_BYTES + 1)
        garment_bytes = await garment_file.read(MAX_IMAGE_BYTES + 1)
        if not person_bytes or not garment_bytes:
            raise HTTPException(status_code=400, detail="Empty image")
        if len(person_bytes) > MAX_IMAGE_BYTES or len(garment_bytes) > MAX_IMAGE_BYTES:
            raise HTTPException(status_code=413, detail="Image exceeds 8 MB limit")

        try:
            person_img = Image.open(io.BytesIO(person_bytes)).convert("RGB")
            garment_img = Image.open(io.BytesIO(garment_bytes)).convert("RGB")
        except Exception as exc:
            raise HTTPException(status_code=400, detail="Invalid image format") from exc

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
