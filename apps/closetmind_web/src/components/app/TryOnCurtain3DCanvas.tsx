import { useEffect, useMemo, useRef } from 'react';
import * as THREE from 'three';
import { Canvas, useFrame, useThree } from '@react-three/fiber';

export interface TryOnCurtain3DCanvasProps {
  isOpen: boolean;
  onExitComplete?: () => void;
}

const SEGMENTS_X = 34;
const SEGMENTS_Y = 42;
const RINGS_PER_PANEL = 6;
const PLEAT_COUNT = 6;

const BRASS_ROD_COLOR = '#C2A062';
const BRASS_RING_COLOR = '#B89352';

function createLinenTextures(): {
  colorMap: THREE.CanvasTexture;
  bumpMap: THREE.CanvasTexture;
} {
  const size = 256;

  // Color map: warm sand-cream woven linen with subtle slub threads
  const colorCanvas = document.createElement('canvas');
  colorCanvas.width = size;
  colorCanvas.height = size;
  const cCtx = colorCanvas.getContext('2d')!;
  cCtx.fillStyle = '#EBE2D2';
  cCtx.fillRect(0, 0, size, size);

  // Subtle woven warp/weft grid + organic linen slub variation
  for (let y = 0; y < size; y += 2) {
    const shade = (y * 17) % 11;
    cCtx.fillStyle =
      shade < 3
        ? 'rgba(212, 198, 174, 0.24)'
        : shade < 7
          ? 'rgba(244, 238, 226, 0.22)'
          : 'rgba(224, 213, 193, 0.18)';
    cCtx.fillRect(0, y, size, 1);
  }
  for (let x = 0; x < size; x += 2) {
    const shade = (x * 23) % 13;
    cCtx.fillStyle =
      shade < 4
        ? 'rgba(212, 198, 174, 0.22)'
        : shade < 8
          ? 'rgba(244, 238, 226, 0.20)'
          : 'rgba(224, 213, 193, 0.14)';
    cCtx.fillRect(x, 0, 1, size);
  }

  // Fine organic linen slub flecks
  for (let i = 0; i < 420; i++) {
    const x = (i * 73) % size;
    const y = (i * 137) % size;
    const len = 4 + (i % 10);
    cCtx.fillStyle =
      i % 2 === 0 ? 'rgba(205, 190, 165, 0.22)' : 'rgba(250, 246, 238, 0.26)';
    if (i % 3 === 0) {
      cCtx.fillRect(x, y, 1, len);
    } else {
      cCtx.fillRect(x, y, len, 1);
    }
  }

  const colorMap = new THREE.CanvasTexture(colorCanvas);
  colorMap.colorSpace = THREE.SRGBColorSpace;
  colorMap.wrapS = THREE.RepeatWrapping;
  colorMap.wrapT = THREE.RepeatWrapping;
  colorMap.repeat.set(3.5, 5.5);

  // Bump map: tactile woven cloth micro-relief
  const bumpCanvas = document.createElement('canvas');
  bumpCanvas.width = size;
  bumpCanvas.height = size;
  const bCtx = bumpCanvas.getContext('2d')!;
  bCtx.fillStyle = '#808080';
  bCtx.fillRect(0, 0, size, size);

  for (let y = 0; y < size; y += 2) {
    const v = 114 + ((y * 19) % 28);
    bCtx.fillStyle = `rgb(${v},${v},${v})`;
    bCtx.fillRect(0, y, size, 1);
  }
  for (let x = 0; x < size; x += 2) {
    const v = 116 + ((x * 29) % 26);
    bCtx.fillStyle = `rgba(${v},${v},${v},0.55)`;
    bCtx.fillRect(x, 0, 1, size);
  }

  const bumpMap = new THREE.CanvasTexture(bumpCanvas);
  bumpMap.wrapS = THREE.RepeatWrapping;
  bumpMap.wrapT = THREE.RepeatWrapping;
  bumpMap.repeat.set(3.5, 5.5);

  return { colorMap, bumpMap };
}

function deformLinenPanel(
  geometry: THREE.BufferGeometry,
  side: 'left' | 'right',
  panelWidth: number,
  panelHeight: number,
  topY: number,
  outerX: number,
  progress: number,
  velocity: number,
  elapsed: number,
): void {
  const posAttr = geometry.attributes.position as THREE.BufferAttribute;
  const uvAttr = geometry.attributes.uv as THREE.BufferAttribute;
  const count = posAttr.count;

  const dir = side === 'left' ? 1 : -1;
  const pleatFreq = PLEAT_COUNT * Math.PI * 2;
  const pleatAmp = 0.095 + (1 - progress) * 0.055;
  const phaseShift = side === 'left' ? 0 : Math.PI * 0.65;

  for (let i = 0; i < count; i++) {
    const u = uvAttr.getX(i); // 0..1 across panel width
    const v = uvAttr.getY(i); // 0 (bottom hem) .. 1 (top rings)

    // Normalize u from outer edge (0) to inner center edge (1)
    const uFromOuter = side === 'left' ? u : 1 - u;
    const drop = 1 - v; // 0 at pinned brass rings, 1 at bottom hem

    // Base horizontal span from outer edge toward center
    const baseSpan = uFromOuter * panelWidth;

    // Gentle cloth inertia lag when sweeping + graceful waist-curve during reveal
    const lag = -dir * velocity * 0.28 * Math.pow(drop, 1.55);
    const waistCurve = -dir * Math.sin(v * Math.PI) * (1 - progress) * 0.08 * uFromOuter;

    // Soft studio breeze along lower two-thirds
    const breezeFactor = Math.pow(drop, 1.45);
    const breezeX =
      Math.sin(elapsed * 1.35 + v * 3.2 + uFromOuter * 2.1 + phaseShift) *
      0.032 *
      breezeFactor;
    const breezeZ =
      Math.cos(elapsed * 1.15 + uFromOuter * 3.4 - v * 2.4 + phaseShift) *
        0.048 *
        breezeFactor +
      Math.sin(elapsed * 1.9 + uFromOuter * 5.0 + phaseShift) * 0.018 * breezeFactor;

    // Deep 3D sculpted pleats (pinched crisper near top header, fuller below)
    const pinchFactor = v > 0.85 ? 1.12 : 1.0 - drop * 0.14;
    const pleatZ = Math.sin(uFromOuter * pleatFreq + phaseShift) * pleatAmp * pinchFactor;

    const x = outerX + dir * baseSpan + lag + waistCurve + breezeX;
    const y = topY - drop * panelHeight;
    const z = pleatZ + breezeZ;

    posAttr.setXYZ(i, x, y, z);
  }

  posAttr.needsUpdate = true;
  geometry.computeVertexNormals();
}

function CurtainScene({ isOpen, onExitComplete }: TryOnCurtain3DCanvasProps) {
  const viewport = useThree((s) => s.viewport);

  const leftGeo = useMemo(() => new THREE.PlaneGeometry(1, 1, SEGMENTS_X, SEGMENTS_Y), []);
  const rightGeo = useMemo(() => new THREE.PlaneGeometry(1, 1, SEGMENTS_X, SEGMENTS_Y), []);
  const textures = useMemo(() => createLinenTextures(), []);

  useEffect(() => {
    return () => {
      leftGeo.dispose();
      rightGeo.dispose();
      textures.colorMap.dispose();
      textures.bumpMap.dispose();
    };
  }, [leftGeo, rightGeo, textures]);

  const leftMatRef = useRef<THREE.MeshPhysicalMaterial>(null);
  const rightMatRef = useRef<THREE.MeshPhysicalMaterial>(null);
  const accentLightRef = useRef<THREE.PointLight>(null);
  const leftRingsRef = useRef<(THREE.Mesh | null)[]>([]);
  const rightRingsRef = useRef<(THREE.Mesh | null)[]>([]);

  // 0 = fully open (off edges), 1 = fully closed (covering mirror)
  const progressRef = useRef(isOpen ? 1 : 0.04);
  const velocityRef = useRef(0);
  const exitFiredRef = useRef(false);

  useEffect(() => {
    if (!isOpen) {
      exitFiredRef.current = false;
    }
  }, [isOpen]);

  const fullW = viewport.width * 1.04;
  const fullH = viewport.height * 1.03;
  const rodY = viewport.height * 0.468;
  const topY = rodY - 0.045;
  const clothH = topY + fullH * 0.5;
  const halfW = fullW * 0.52;
  const leftOuterX = -fullW * 0.5;
  const rightOuterX = fullW * 0.5;

  useFrame((state, delta) => {
    const dt = Math.min(delta, 0.05);
    const target = isOpen ? 0 : 1;
    const prev = progressRef.current;

    // Smooth spring-damped travel (~0.65s close, ~0.72s sweep open)
    const speed = isOpen ? 4.6 : 5.4;
    const next = THREE.MathUtils.damp(prev, target, speed, dt);
    const rawVelocity = dt > 0 ? (next - prev) / dt : 0;
    velocityRef.current = THREE.MathUtils.damp(velocityRef.current, rawVelocity, 12, dt);
    progressRef.current = next;

    const currentPanelW = Math.max(0.06, halfW * Math.max(0.08, next));
    const elapsed = state.clock.elapsedTime;

    deformLinenPanel(
      leftGeo,
      'left',
      currentPanelW,
      clothH,
      topY,
      leftOuterX,
      next,
      velocityRef.current,
      elapsed,
    );
    deformLinenPanel(
      rightGeo,
      'right',
      currentPanelW,
      clothH,
      topY,
      rightOuterX,
      next,
      velocityRef.current,
      elapsed,
    );

    // Update 12 sliding 3D brass rings along the top rod
    for (let i = 0; i < RINGS_PER_PANEL; i++) {
      const frac = 0.06 + (i / (RINGS_PER_PANEL - 1)) * 0.88;
      const lRing = leftRingsRef.current[i];
      if (lRing) {
        lRing.position.set(leftOuterX + frac * currentPanelW, rodY, 0.024);
      }
      const rRing = rightRingsRef.current[i];
      if (rRing) {
        rRing.position.set(rightOuterX - frac * currentPanelW, rodY, 0.024);
      }
    }

    // Subtle fade only in the final ~8% of sweeping open
    const opacity = next < 0.08 ? THREE.MathUtils.clamp(next / 0.08, 0, 1) : 1;
    if (leftMatRef.current) {
      leftMatRef.current.opacity = opacity;
      leftMatRef.current.transparent = opacity < 0.999;
    }
    if (rightMatRef.current) {
      rightMatRef.current.opacity = opacity;
      rightMatRef.current.transparent = opacity < 0.999;
    }

    // Gentle warm drifting studio light across folds
    if (accentLightRef.current) {
      accentLightRef.current.position.x = Math.sin(elapsed * 0.7) * (fullW * 0.3);
    }

    if (isOpen && next <= 0.012 && !exitFiredRef.current) {
      exitFiredRef.current = true;
      onExitComplete?.();
    }
  });

  return (
    <>
      <ambientLight color="#F8F2E7" intensity={1.05} />
      <directionalLight position={[-2.6, 2.4, 3.6]} color="#FFF9EE" intensity={1.95} />
      <directionalLight position={[2.4, -0.8, 2.2]} color="#E8D8BE" intensity={0.55} />
      <pointLight
        ref={accentLightRef}
        position={[0, 0.4, 2.4]}
        color="#FFEAD0"
        intensity={0.9}
        distance={8}
      />

      {/* Brushed Brass Curtain Rod + End Finials */}
      <group position={[0, rodY, 0.02]}>
        <mesh rotation={[0, 0, Math.PI / 2]}>
          <cylinderGeometry args={[0.022, 0.022, fullW, 20]} />
          <meshStandardMaterial color={BRASS_ROD_COLOR} metalness={0.84} roughness={0.28} />
        </mesh>
        <mesh position={[-fullW * 0.485, 0, 0]}>
          <sphereGeometry args={[0.036, 16, 16]} />
          <meshStandardMaterial color={BRASS_ROD_COLOR} metalness={0.86} roughness={0.24} />
        </mesh>
        <mesh position={[fullW * 0.485, 0, 0]}>
          <sphereGeometry args={[0.036, 16, 16]} />
          <meshStandardMaterial color={BRASS_ROD_COLOR} metalness={0.86} roughness={0.24} />
        </mesh>
      </group>

      {/* 12 Sliding 3D Brass Eyelet Rings */}
      {Array.from({ length: RINGS_PER_PANEL }, (_, idx) => (
        <mesh
          key={`left-ring-${idx}`}
          ref={(el) => {
            leftRingsRef.current[idx] = el;
          }}
          position={[leftOuterX, rodY, 0.024]}
          rotation={[0, Math.PI * 0.14, 0]}
        >
          <torusGeometry args={[0.044, 0.0085, 10, 22]} />
          <meshStandardMaterial color={BRASS_RING_COLOR} metalness={0.86} roughness={0.26} />
        </mesh>
      ))}
      {Array.from({ length: RINGS_PER_PANEL }, (_, idx) => (
        <mesh
          key={`right-ring-${idx}`}
          ref={(el) => {
            rightRingsRef.current[idx] = el;
          }}
          position={[rightOuterX, rodY, 0.024]}
          rotation={[0, -Math.PI * 0.14, 0]}
        >
          <torusGeometry args={[0.044, 0.0085, 10, 22]} />
          <meshStandardMaterial color={BRASS_RING_COLOR} metalness={0.86} roughness={0.26} />
        </mesh>
      ))}

      {/* Left & Right 3D Linen Panels */}
      <mesh geometry={leftGeo}>
        <meshPhysicalMaterial
          ref={leftMatRef}
          color="#EFE7D8"
          map={textures.colorMap}
          bumpMap={textures.bumpMap}
          bumpScale={0.018}
          roughness={0.92}
          metalness={0}
          sheen={0.58}
          sheenRoughness={0.78}
          sheenColor="#FFFDF8"
          side={THREE.DoubleSide}
        />
      </mesh>
      <mesh geometry={rightGeo}>
        <meshPhysicalMaterial
          ref={rightMatRef}
          color="#EFE7D8"
          map={textures.colorMap}
          bumpMap={textures.bumpMap}
          bumpScale={0.018}
          roughness={0.92}
          metalness={0}
          sheen={0.58}
          sheenRoughness={0.78}
          sheenColor="#FFFDF8"
          side={THREE.DoubleSide}
        />
      </mesh>
    </>
  );
}

export default function TryOnCurtain3DCanvas({
  isOpen,
  onExitComplete,
}: TryOnCurtain3DCanvasProps) {
  return (
    <Canvas
      dpr={[1, 2]}
      gl={{ antialias: true, alpha: true, powerPreference: 'high-performance' }}
      camera={{ position: [0, 0, 5.4], fov: 35 }}
      style={{ width: '100%', height: '100%', display: 'block' }}
    >
      <CurtainScene isOpen={isOpen} onExitComplete={onExitComplete} />
    </Canvas>
  );
}
