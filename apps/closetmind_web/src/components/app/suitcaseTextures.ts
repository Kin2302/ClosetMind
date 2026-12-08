import * as THREE from 'three';
import { formatDestinationStampCode } from './suitcaseHelpers';

function finalizeTexture(canvas: HTMLCanvasElement, repeatX = 1, repeatY = 1): THREE.CanvasTexture {
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  if (repeatX !== 1 || repeatY !== 1) {
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(repeatX, repeatY);
  }
  tex.needsUpdate = true;
  return tex;
}

export function createLinenShellTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    ctx.fillStyle = '#EFE8DC';
    ctx.fillRect(0, 0, size, size);

    // Subtle woven linen warp & weft lines
    ctx.fillStyle = 'rgba(182, 165, 140, 0.14)';
    for (let i = 0; i < size; i += 4) {
      ctx.fillRect(i, 0, 1, size);
      ctx.fillRect(0, i, size, 1);
    }
    ctx.fillStyle = 'rgba(255, 252, 246, 0.25)';
    for (let i = 2; i < size; i += 8) {
      ctx.fillRect(i, 0, 1, size);
      ctx.fillRect(0, i, size, 1);
    }

    // Soft warm edge shading
    const grad = ctx.createRadialGradient(size / 2, size / 2, 40, size / 2, size / 2, size * 0.72);
    grad.addColorStop(0, 'rgba(255, 252, 246, 0.12)');
    grad.addColorStop(1, 'rgba(154, 122, 92, 0.12)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, size, size);
  }

  return finalizeTexture(canvas, 2, 2);
}

export function createLeatherTexture(baseHex = '#9A582F'): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    ctx.fillStyle = baseHex;
    ctx.fillRect(0, 0, size, size);

    // Subtle organic leather grain speckles
    for (let y = 0; y < size; y += 6) {
      for (let x = 0; x < size; x += 6) {
        const shade = ((x * 17 + y * 31) % 11) > 5 ? 'rgba(255,244,230,0.06)' : 'rgba(28,18,12,0.09)';
        ctx.fillStyle = shade;
        ctx.fillRect(x, y, 3, 2);
      }
    }

    // Cream saddle stitching along left & right edges
    ctx.save();
    ctx.strokeStyle = 'rgba(247, 241, 229, 0.78)';
    ctx.lineWidth = 2.2;
    ctx.setLineDash([7, 5]);
    ctx.beginPath();
    ctx.moveTo(14, 6);
    ctx.lineTo(14, size - 6);
    ctx.moveTo(size - 14, 6);
    ctx.lineTo(size - 14, size - 6);
    ctx.stroke();
    ctx.restore();
  }

  return finalizeTexture(canvas);
}

export function createLiningStripeTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    ctx.fillStyle = '#F7F1E5';
    ctx.fillRect(0, 0, size, size);

    for (let x = 0; x < size; x += 32) {
      ctx.fillStyle = '#E5DAC8';
      ctx.fillRect(x, 0, 10, size);
      ctx.fillStyle = 'rgba(198, 125, 75, 0.22)';
      ctx.fillRect(x + 14, 0, 2, size);
    }

    // Fine fabric cross-thread
    ctx.fillStyle = 'rgba(255, 255, 255, 0.22)';
    for (let y = 0; y < size; y += 4) {
      ctx.fillRect(0, y, size, 1);
    }
  }

  return finalizeTexture(canvas, 3, 2);
}

export function createFabricWeaveTexture(pattern?: string | null): THREE.CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(0, 0, size, size);

    if (pattern === 'striped') {
      ctx.fillStyle = 'rgba(28, 25, 23, 0.14)';
      for (let y = 0; y < size; y += 16) {
        ctx.fillRect(0, y, size, 5);
      }
    } else if (pattern === 'plaid') {
      ctx.fillStyle = 'rgba(28, 25, 23, 0.1)';
      for (let i = 0; i < size; i += 24) {
        ctx.fillRect(i, 0, 4, size);
        ctx.fillRect(0, i, size, 4);
      }
    }

    // Gentle cotton/knit micro-weave
    ctx.fillStyle = 'rgba(120, 105, 90, 0.08)';
    for (let y = 0; y < size; y += 4) {
      ctx.fillRect(0, y, size, 1);
    }
    ctx.fillStyle = 'rgba(255, 255, 255, 0.14)';
    for (let x = 0; x < size; x += 4) {
      ctx.fillRect(x, 0, 1, size);
    }
  }

  return finalizeTexture(canvas, 2, 2);
}

export function createDestinationPostcardTexture(
  destination: string,
  country: string | null,
  tempLabel: string | null,
  conceptLabel: string | null,
): THREE.CanvasTexture {
  const w = 512;
  const h = 340;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    // Ivory cotton postcard stock
    ctx.fillStyle = '#FBF7EE';
    ctx.fillRect(0, 0, w, h);

    // Subtle warm paper vignette
    const grad = ctx.createLinearGradient(0, 0, w, h);
    grad.addColorStop(0, 'rgba(255, 252, 245, 0.45)');
    grad.addColorStop(1, 'rgba(222, 206, 184, 0.45)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, w, h);

    // Outer & inner antique gold border
    ctx.strokeStyle = '#C59254';
    ctx.lineWidth = 4;
    ctx.strokeRect(14, 14, w - 28, h - 28);
    ctx.strokeStyle = 'rgba(197, 146, 84, 0.45)';
    ctx.lineWidth = 1.5;
    ctx.strokeRect(24, 24, w - 48, h - 48);

    // Top small Atelier header
    ctx.fillStyle = '#7C4116';
    ctx.font = '600 15px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.textAlign = 'left';
    ctx.fillText('CLOSETMIND ATELIER · POSTCARD', 40, 56);

    // Circular stamp postmark on top-right
    const stampCode = formatDestinationStampCode(destination);
    const sx = w - 84;
    const sy = 78;
    ctx.save();
    ctx.translate(sx, sy);
    ctx.rotate(-0.18);
    ctx.strokeStyle = '#B86A3B';
    ctx.lineWidth = 2.5;
    ctx.beginPath();
    ctx.arc(0, 0, 34, 0, Math.PI * 2);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(0, 0, 26, 0, Math.PI * 2);
    ctx.lineWidth = 1.2;
    ctx.stroke();
    ctx.fillStyle = '#9A4E22';
    ctx.font = '700 18px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(stampCode, 0, 1);
    ctx.restore();

    // Destination title
    const cleanDest = (destination.trim() || 'Chuyến đi').slice(0, 24);
    ctx.fillStyle = '#181715';
    ctx.font = '700 42px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
    ctx.fillText(cleanDest, 40, 148);

    if (country) {
      ctx.fillStyle = '#4A443E';
      ctx.font = '500 20px "Be Vietnam Pro", system-ui, sans-serif';
      ctx.fillText(country.slice(0, 28), 40, 182);
    }

    // Divider line
    ctx.strokeStyle = 'rgba(197, 146, 84, 0.5)';
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(40, 208);
    ctx.lineTo(w - 40, 208);
    ctx.stroke();

    // Weather & Concept footer
    ctx.fillStyle = '#2D6342';
    ctx.font = '600 18px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.fillText(tempLabel || 'Thời tiết đã cập nhật', 40, 246);

    if (conceptLabel) {
      ctx.fillStyle = '#4A443E';
      ctx.font = '500 16px "Be Vietnam Pro", system-ui, sans-serif';
      ctx.fillText(`Concept: ${conceptLabel.slice(0, 34)}`, 40, 278);
    }
  }

  return finalizeTexture(canvas);
}

export function createOuterStickerTexture(destination: string): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    ctx.clearRect(0, 0, size, size);

    const cx = size / 2;
    const cy = size / 2;

    // Cream sticker circle
    ctx.fillStyle = '#FAF3E6';
    ctx.beginPath();
    ctx.arc(cx, cy, 114, 0, Math.PI * 2);
    ctx.fill();

    // Terracotta vintage ring
    ctx.strokeStyle = '#C67D4B';
    ctx.lineWidth = 8;
    ctx.beginPath();
    ctx.arc(cx, cy, 102, 0, Math.PI * 2);
    ctx.stroke();

    ctx.strokeStyle = '#2D6342';
    ctx.lineWidth = 2.5;
    ctx.beginPath();
    ctx.arc(cx, cy, 88, 0, Math.PI * 2);
    ctx.stroke();

    const code = formatDestinationStampCode(destination);
    ctx.fillStyle = '#7C4116';
    ctx.font = '700 54px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(code, cx, cy - 10);

    ctx.fillStyle = '#181715';
    ctx.font = '600 17px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.fillText((destination.trim() || 'ATELIER').slice(0, 14).toUpperCase(), cx, cy + 38);
  }

  return finalizeTexture(canvas);
}

export function createLuggageTagTexture(
  destination: string,
  progressLabel: string,
): THREE.CanvasTexture {
  const w = 256;
  const h = 384;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    // Rich cognac leather tag body
    ctx.fillStyle = '#8F4F28';
    ctx.fillRect(0, 0, w, h);

    // Cream stitched border
    ctx.save();
    ctx.strokeStyle = 'rgba(247, 241, 229, 0.8)';
    ctx.lineWidth = 3;
    ctx.setLineDash([8, 6]);
    ctx.strokeRect(14, 14, w - 28, h - 28);
    ctx.restore();

    // Top brass eyelet ring
    ctx.fillStyle = '#D4A85C';
    ctx.beginPath();
    ctx.arc(w / 2, 46, 16, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#4A2B16';
    ctx.beginPath();
    ctx.arc(w / 2, 46, 8, 0, Math.PI * 2);
    ctx.fill();

    // Inner cream insert window
    ctx.fillStyle = '#FAF3E6';
    ctx.fillRect(32, 92, w - 64, 240);
    ctx.strokeStyle = '#C59254';
    ctx.lineWidth = 2;
    ctx.strokeRect(32, 92, w - 64, 240);

    const code = formatDestinationStampCode(destination);
    ctx.fillStyle = '#7C4116';
    ctx.font = '700 44px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(code, w / 2, 168);

    ctx.fillStyle = '#181715';
    ctx.font = '600 18px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.fillText((destination.trim() || 'CHUYẾN ĐI').slice(0, 14), w / 2, 224);

    ctx.fillStyle = '#2D6342';
    ctx.font = '700 20px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.fillText(progressLabel, w / 2, 278);
  }

  return finalizeTexture(canvas);
}
