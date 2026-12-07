"""
ClosetMind v2 — Modal Serverless GPU Endpoint for OmniTry (Shoes, Bags & Accessories).

Cost & Security Design:
- Runs on Modal Free Tier ($30/month credit) with scale-to-zero (`scaledown_window=90`) on L40S.
- Model weights (`Kunbyte-AI/OmniTry`) are cached once in Modal Volume (`closetmind-omnitry-weights`).
- Protected by Bearer token authentication via Modal Secret (`closetmind-tryon-secret`,
  key `TRYON_API_SECRET`). Never expose this endpoint publicly without authentication.
- Processes user photos strictly in-memory; never writes user images to disk or Volume.

One-time deployment steps (run manually only after confirmation):
    modal secret create closetmind-tryon-secret TRYON_API_SECRET="<strong-32+-char-secret>"
    modal deploy modal/omnitry_modal.py
"""

from __future__ import annotations

import hmac
import io
import os
from pathlib import Path

import modal

APP_NAME = "closetmind-omnitry"
WEIGHTS_DIR = Path("/weights/omnitry")
MAX_IMAGE_BYTES = 8 * 1024 * 1024
MAX_REQUEST_BYTES = 18 * 1024 * 1024
MAX_IMAGE_DIMENSION = 4096
MAX_IMAGE_PIXELS = 16_000_000
MAX_INFERENCE_DIMENSION = 2048
OMNITRY_MODEL_REVISION = os.environ.get("OMNITRY_MODEL_REVISION", "").strip() or None
ALLOWED_CATEGORIES = {
    "shoes",
    "accessory",
    "bag",
    "glasses",
    "hat",
    "watch",
    "jewelry",
}

DEFAULT_PROMPTS = {
    "shoes": "wearing these shoes on feet naturally",
    "accessory": "wearing this fashion accessory naturally",
    "bag": "carrying this bag naturally",
    "glasses": "wearing these glasses on face naturally",
    "hat": "wearing this hat on head naturally",
    "watch": "wearing this watch on wrist naturally",
    "jewelry": "wearing this jewelry piece naturally",
}

app = modal.App(APP_NAME)
weights_volume = modal.Volume.from_name("closetmind-omnitry-weights", create_if_missing=True)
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
        "diffusers>=0.32.0,<1.0",
        "transformers>=4.46.0,<5.0",
        "accelerate>=1.0.0,<2.0",
        "peft>=0.13.0,<1.0",
        "safetensors>=0.4.5,<1.0",
        "huggingface_hub>=0.25.0,<1.0",
    )
)

with image.imports():
    from fastapi import HTTPException, Request
    from fastapi.responses import Response


@app.cls(
    image=image,
    gpu="L40S",
    max_containers=1,
    scaledown_window=90,
    timeout=240,
    volumes={"/weights": weights_volume},
    secrets=[tryon_secret],
)
class OmniTryService:
    @modal.enter()
    def load_model(self) -> None:
        from huggingface_hub import snapshot_download
        import torch

        if not (WEIGHTS_DIR / "model_index.json").exists() and not any(WEIGHTS_DIR.glob("*.safetensors")):
            WEIGHTS_DIR.mkdir(parents=True, exist_ok=True)
            download_kwargs = {
                "repo_id": "Kunbyte-AI/OmniTry",
                "local_dir": str(WEIGHTS_DIR),
                "local_dir_use_symlinks": False,
            }
            if OMNITRY_MODEL_REVISION:
                download_kwargs["revision"] = OMNITRY_MODEL_REVISION
            snapshot_download(**download_kwargs)
            weights_volume.commit()

        from diffusers import AutoPipelineForImage2Image

        self.dtype = torch.bfloat16
        self.pipe = AutoPipelineForImage2Image.from_pretrained(
            str(WEIGHTS_DIR),
            torch_dtype=self.dtype,
        ).to("cuda")

    @staticmethod
    def _verify_bearer(request: Request) -> None:
        expected_secret = os.environ.get("TRYON_API_SECRET", "")
        auth_header = request.headers.get("authorization", "")
        if not expected_secret or not auth_header.startswith("Bearer "):
            raise HTTPException(status_code=401, detail="Unauthorized")
        provided_secret = auth_header[7:]
        if not hmac.compare_digest(provided_secret, expected_secret):
            raise HTTPException(status_code=401, detail="Unauthorized")

    @modal.fastapi_endpoint(method="POST")
    async def try_on_accessory(self, request: Request):
        from PIL import Image

        self._verify_bearer(request)

        content_length = request.headers.get("content-length")
        if content_length:
            try:
                if int(content_length) > MAX_REQUEST_BYTES:
                    raise HTTPException(status_code=413, detail="Request exceeds 18 MB limit")
            except ValueError as exc:
                raise HTTPException(status_code=400, detail="Invalid Content-Length") from exc

        form = await request.form()
        try:
            person_file = form.get("person_image")
            garment_file = form.get("garment_image")
            category = str(form.get("category", "")).strip().lower()
            item_prompt = str(form.get("item_prompt", "")).strip()[:240]

            if (
                person_file is None
                or not hasattr(person_file, "read")
                or garment_file is None
                or not hasattr(garment_file, "read")
            ):
                raise HTTPException(status_code=400, detail="Missing input images")
            if category not in ALLOWED_CATEGORIES:
                raise HTTPException(status_code=400, detail="Invalid category")

            person_bytes = await person_file.read(MAX_IMAGE_BYTES + 1)
            garment_bytes = await garment_file.read(MAX_IMAGE_BYTES + 1)
        finally:
            await form.close()
        if not person_bytes or not garment_bytes:
            raise HTTPException(status_code=400, detail="Empty image")
        if len(person_bytes) > MAX_IMAGE_BYTES or len(garment_bytes) > MAX_IMAGE_BYTES:
            raise HTTPException(status_code=413, detail="Image exceeds 8 MB limit")

        Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS
        try:
            with Image.open(io.BytesIO(person_bytes)) as opened_person:
                if (
                    opened_person.width <= 0
                    or opened_person.height <= 0
                    or opened_person.width > MAX_IMAGE_DIMENSION
                    or opened_person.height > MAX_IMAGE_DIMENSION
                    or opened_person.width * opened_person.height > MAX_IMAGE_PIXELS
                ):
                    raise HTTPException(
                        status_code=400,
                        detail="Image dimensions exceed 4096px or 16 MP limit",
                    )
                person_img = opened_person.convert("RGB")
            with Image.open(io.BytesIO(garment_bytes)) as opened_garment:
                if (
                    opened_garment.width <= 0
                    or opened_garment.height <= 0
                    or opened_garment.width > MAX_IMAGE_DIMENSION
                    or opened_garment.height > MAX_IMAGE_DIMENSION
                    or opened_garment.width * opened_garment.height > MAX_IMAGE_PIXELS
                ):
                    raise HTTPException(
                        status_code=400,
                        detail="Image dimensions exceed 4096px or 16 MP limit",
                    )
                garment_img = opened_garment.convert("RGB")
            person_img.thumbnail((MAX_INFERENCE_DIMENSION, MAX_INFERENCE_DIMENSION))
            garment_img.thumbnail((MAX_INFERENCE_DIMENSION, MAX_INFERENCE_DIMENSION))
        except HTTPException:
            raise
        except Exception as exc:
            raise HTTPException(status_code=400, detail="Invalid image format") from exc

        prompt = item_prompt or DEFAULT_PROMPTS[category]
        result = self.pipe(
            prompt=prompt,
            image=person_img,
            control_image=garment_img,
            num_inference_steps=28,
            guidance_scale=3.5,
        )
        output_image = result.images[0]
        buffer = io.BytesIO()
        output_image.save(buffer, format="PNG")
        return Response(
            content=buffer.getvalue(),
            media_type="image/png",
            headers={"Cache-Control": "no-store"},
        )

