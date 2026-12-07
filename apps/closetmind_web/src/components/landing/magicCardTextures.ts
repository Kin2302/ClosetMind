import * as THREE from 'three';
import type { HeroOutfit } from './heroOutfits';

function drawFourPointStar(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  outerR: number,
  innerR: number,
  fillStyle: string,
) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const angle = (i * Math.PI) / 4;
    const r = i % 2 === 0 ? outerR : innerR;
    const x = Math.cos(angle) * r;
    const y = Math.sin(angle) * r;
    if (i === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }
  ctx.closePath();
  ctx.fillStyle = fillStyle;
  ctx.fill();
  ctx.restore();
}

function drawOrnateBorder(ctx: CanvasRenderingContext2D, w: number, h: number) {
  const gold = '#C59254';
  const softGold = 'rgba(197, 146, 84, 0.55)';

  // Outer solid antique-gold frame
  ctx.strokeStyle = gold;
  ctx.lineWidth = 5;
  ctx.strokeRect(18, 18, w - 36, h - 36);

  // Inner fine dotted filigree frame
  ctx.save();
  ctx.strokeStyle = softGold;
  ctx.lineWidth = 2;
  ctx.setLineDash([4, 6]);
  ctx.strokeRect(30, 30, w - 60, h - 60);
  ctx.restore();

  // Corner 4-point Atelier stars
  const corners = [
    [42, 42],
    [w - 42, 42],
    [42, h - 42],
    [w - 42, h - 42],
  ];
  for (const [cx, cy] of corners) {
    drawFourPointStar(ctx, cx, cy, 11, 3.5, gold);
  }
}

function buildArchPath(
  ctx: CanvasRenderingContext2D,
  left: number,
  top: number,
  right: number,
  bottom: number,
) {
  const width = right - left;
  const radius = width / 2;
  const archCenterY = top + radius;
  const cornerR = 18;

  ctx.beginPath();
  ctx.moveTo(left, bottom - cornerR);
  ctx.lineTo(left, archCenterY);
  ctx.arc(left + radius, archCenterY, radius, Math.PI, 0, false);
  ctx.lineTo(right, bottom - cornerR);
  ctx.quadraticCurveTo(right, bottom, right - cornerR, bottom);
  ctx.lineTo(left + cornerR, bottom);
  ctx.quadraticCurveTo(left, bottom, left, bottom - cornerR);
  ctx.closePath();
}

export function createMagicCardFrontTexture(
  outfit: HeroOutfit,
  sourceImage: CanvasImageSource | undefined,
): THREE.CanvasTexture {
  const w = 512;
  const h = 800;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    // Warm ivory parchment background with champagne center glow
    ctx.fillStyle = '#FBF7F0';
    ctx.fillRect(0, 0, w, h);

    const glow = ctx.createRadialGradient(w / 2, h * 0.42, 30, w / 2, h * 0.42, 380);
    glow.addColorStop(0, 'rgba(255, 252, 245, 0.95)');
    glow.addColorStop(1, 'rgba(237, 226, 210, 0.45)');
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, w, h);

    drawOrnateBorder(ctx, w, h);

    // Top Roman numeral crest
    ctx.fillStyle = '#7C4116';
    ctx.font = '700 28px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(outfit.romanNumeral, w / 2, 74);

    // Flanking small golden dots around numeral
    ctx.fillStyle = '#C59254';
    ctx.beginPath();
    ctx.arc(w / 2 - 44, 74, 3.5, 0, Math.PI * 2);
    ctx.arc(w / 2 + 44, 74, 3.5, 0, Math.PI * 2);
    ctx.fill();

    // Arch window (x: 54..458, y: 112..626)
    const archLeft = 54;
    const archTop = 112;
    const archRight = 458;
    const archBottom = 626;

    ctx.save();
    buildArchPath(ctx, archLeft, archTop, archRight, archBottom);
    ctx.clip();

    ctx.fillStyle = '#EDE7DC';
    ctx.fillRect(archLeft, archTop, archRight - archLeft, archBottom - archTop);

    if (sourceImage) {
      const imgW =
        'naturalWidth' in sourceImage
          ? sourceImage.naturalWidth || 720
          : 'width' in sourceImage
            ? Number(sourceImage.width) || 720
            : 720;
      const imgH =
        'naturalHeight' in sourceImage
          ? sourceImage.naturalHeight || 1080
          : 'height' in sourceImage
            ? Number(sourceImage.height) || 1080
            : 1080;

      const boxW = archRight - archLeft;
      const boxH = archBottom - archTop;
      const scale = Math.max(boxW / imgW, boxH / imgH);
      const drawW = imgW * scale;
      const drawH = imgH * scale;
      const drawX = archLeft + (boxW - drawW) * 0.5;
      // Bias slightly toward top so head & full outfit stay framed cleanly
      const drawY = archTop + (boxH - drawH) * 0.08;
      ctx.drawImage(sourceImage, drawX, drawY, drawW, drawH);
    }

    // Subtle warm bottom inner gradient inside arch
    const innerGrad = ctx.createLinearGradient(0, archBottom - 110, 0, archBottom);
    innerGrad.addColorStop(0, 'rgba(28, 25, 23, 0)');
    innerGrad.addColorStop(1, 'rgba(28, 25, 23, 0.16)');
    ctx.fillStyle = innerGrad;
    ctx.fillRect(archLeft, archBottom - 110, archRight - archLeft, 110);
    ctx.restore();

    // Double gold arch outline
    ctx.strokeStyle = '#C59254';
    ctx.lineWidth = 3.5;
    buildArchPath(ctx, archLeft, archTop, archRight, archBottom);
    ctx.stroke();

    ctx.strokeStyle = 'rgba(197, 146, 84, 0.45)';
    ctx.lineWidth = 1.5;
    buildArchPath(ctx, archLeft + 6, archTop + 6, archRight - 6, archBottom - 6);
    ctx.stroke();

    // Divider line + center diamond above title
    ctx.strokeStyle = 'rgba(197, 146, 84, 0.75)';
    ctx.lineWidth = 1.8;
    ctx.beginPath();
    ctx.moveTo(84, 654);
    ctx.lineTo(w / 2 - 14, 654);
    ctx.moveTo(w / 2 + 14, 654);
    ctx.lineTo(w - 84, 654);
    ctx.stroke();
    drawFourPointStar(ctx, w / 2, 654, 7, 2.5, '#C59254');

    // Bottom Tarot card name
    ctx.fillStyle = '#1C1917';
    ctx.font = '700 42px "Playfair Display", Georgia, serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(outfit.shortLabel, w / 2, 700);

    // Subtle uppercase tracked subtitle
    ctx.fillStyle = '#7C4116';
    ctx.font = '600 15px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.fillText('P H É P   B I Ế N   H Ì N H', w / 2, 742);
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  return tex;
}

export function createMagicCardBackTexture(): THREE.CanvasTexture {
  const w = 512;
  const h = 800;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    // Deep velvety espresso base
    ctx.fillStyle = '#1D1815';
    ctx.fillRect(0, 0, w, h);

    // Warm amber radial center glow
    const glow = ctx.createRadialGradient(w / 2, h / 2, 20, w / 2, h / 2, 320);
    glow.addColorStop(0, 'rgba(124, 77, 43, 0.46)');
    glow.addColorStop(0.55, 'rgba(61, 44, 31, 0.35)');
    glow.addColorStop(1, 'rgba(29, 24, 21, 0)');
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, w, h);

    drawOrnateBorder(ctx, w, h);

    const cx = w / 2;
    const cy = h / 2;

    // Fine celestial radial rays
    ctx.save();
    ctx.strokeStyle = 'rgba(218, 174, 114, 0.25)';
    ctx.lineWidth = 1.5;
    for (let i = 0; i < 16; i++) {
      const a = (i * Math.PI) / 8;
      const r1 = i % 2 === 0 ? 52 : 76;
      const r2 = i % 2 === 0 ? 185 : 148;
      ctx.beginPath();
      ctx.moveTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1);
      ctx.lineTo(cx + Math.cos(a) * r2, cy + Math.sin(a) * r2);
      ctx.stroke();
    }
    ctx.restore();

    // Concentric fine gold circles
    const radii = [168, 146, 98];
    for (let i = 0; i < radii.length; i++) {
      ctx.strokeStyle = i === 1 ? 'rgba(218, 174, 114, 0.45)' : '#D5A464';
      ctx.lineWidth = i === 0 ? 3 : 1.8;
      ctx.beginPath();
      ctx.arc(cx, cy, radii[i], 0, Math.PI * 2);
      ctx.stroke();
    }

    // 8-point compass star in the center
    ctx.save();
    ctx.translate(cx, cy);
    for (let layer = 0; layer < 2; layer++) {
      ctx.rotate(layer === 1 ? Math.PI / 4 : 0);
      const outer = layer === 0 ? 86 : 62;
      const inner = layer === 0 ? 18 : 14;
      ctx.beginPath();
      for (let i = 0; i < 8; i++) {
        const a = (i * Math.PI) / 4;
        const r = i % 2 === 0 ? outer : inner;
        if (i === 0) ctx.moveTo(Math.cos(a) * r, Math.sin(a) * r);
        else ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r);
      }
      ctx.closePath();
      ctx.fillStyle = layer === 0 ? '#E4B879' : '#B88246';
      ctx.fill();
    }
    ctx.restore();

    // Center bright star dot
    drawFourPointStar(ctx, cx, cy, 18, 6, '#FFF5E0');

    // Top & bottom crescent moons
    const drawCrescent = (my: number, flip: number) => {
      ctx.save();
      ctx.translate(cx, my);
      ctx.scale(1, flip);
      ctx.fillStyle = '#D5A464';
      ctx.beginPath();
      ctx.arc(0, 0, 26, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#1D1815';
      ctx.beginPath();
      ctx.arc(0, -10, 22, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    };
    drawCrescent(132, 1);
    drawCrescent(h - 132, -1);

    // Subtle Atelier mark
    ctx.fillStyle = 'rgba(229, 184, 121, 0.85)';
    ctx.font = '600 16px "Be Vietnam Pro", system-ui, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('C L O S E T M I N D', cx, h - 78);
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  return tex;
}

export function createFairyWingTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');

  if (ctx) {
    // Wing anchored at left-center (x = 4, y = 128) extending rightward
    const grad = ctx.createRadialGradient(18, 128, 10, 130, 128, 220);
    grad.addColorStop(0, 'rgba(255, 250, 236, 0.94)');
    grad.addColorStop(0.55, 'rgba(232, 173, 110, 0.58)');
    grad.addColorStop(1, 'rgba(214, 140, 74, 0.18)');

    // Upper & lower butterfly wing silhouette
    ctx.beginPath();
    ctx.moveTo(6, 128);
    ctx.bezierCurveTo(48, 24, 198, 14, 240, 62);
    ctx.bezierCurveTo(250, 104, 192, 132, 142, 136);
    ctx.bezierCurveTo(194, 152, 222, 194, 184, 226);
    ctx.bezierCurveTo(136, 244, 52, 206, 6, 136);
    ctx.closePath();

    ctx.fillStyle = grad;
    ctx.fill();

    // Luminous golden rim
    ctx.strokeStyle = 'rgba(255, 238, 202, 0.9)';
    ctx.lineWidth = 4;
    ctx.stroke();

    // Delicate wing veins
    ctx.strokeStyle = 'rgba(255, 244, 218, 0.6)';
    ctx.lineWidth = 2;
    const veins: [number, number, number, number][] = [
      [110, 66, 224, 68],
      [120, 96, 218, 104],
      [96, 162, 174, 196],
      [78, 178, 132, 214],
    ];
    for (const [cx, cy, ex, ey] of veins) {
      ctx.beginPath();
      ctx.moveTo(14, 130);
      ctx.quadraticCurveTo(cx, cy, ex, ey);
      ctx.stroke();
    }
  }

  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export function createSparkleTexture(): THREE.CanvasTexture {
  const canvas = document.createElement('canvas');
  canvas.width = 64;
  canvas.height = 64;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    const grad = ctx.createRadialGradient(32, 32, 2, 32, 32, 30);
    grad.addColorStop(0, 'rgba(255, 250, 235, 1)');
    grad.addColorStop(0.35, 'rgba(229, 155, 92, 0.78)');
    grad.addColorStop(1, 'rgba(229, 155, 92, 0)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 64, 64);
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export function createFloorShadowTexture(): THREE.CanvasTexture {
  const canvas = document.createElement('canvas');
  canvas.width = 256;
  canvas.height = 256;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    const grad = ctx.createRadialGradient(128, 128, 12, 128, 128, 124);
    grad.addColorStop(0, 'rgba(28, 25, 23, 0.26)');
    grad.addColorStop(0.55, 'rgba(28, 25, 23, 0.10)');
    grad.addColorStop(1, 'rgba(28, 25, 23, 0)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 256, 256);
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}
