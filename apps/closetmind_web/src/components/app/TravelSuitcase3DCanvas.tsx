import { useEffect, useMemo, useRef, type RefObject } from 'react';
import * as THREE from 'three';
import { Canvas, useFrame, useThree, type ThreeEvent } from '@react-three/fiber';
import { ContactShadows, OrbitControls, RoundedBox } from '@react-three/drei';
import type { FoldedGarmentVisual, SuitcaseTagId } from './suitcaseHelpers';
import {
  createDestinationPostcardTexture,
  createFabricWeaveTexture,
  createLeatherTexture,
  createLinenShellTexture,
  createLiningStripeTexture,
  createLuggageTagTexture,
  createOuterStickerTexture,
} from './suitcaseTextures';

export interface TravelSuitcase3DCanvasProps {
  mode: 'empty' | 'generating' | 'open';
  isLidOpen: boolean;
  drawerOpen: boolean;
  activeTag: SuitcaseTagId | null;
  destination: string;
  country: string | null;
  tempLabel: string | null;
  conceptLabel: string | null;
  foldedItems: readonly FoldedGarmentVisual[];
  checkedCount: number;
  totalCount: number;
  strapTightness: number;
  tagElementsRef: RefObject<Record<SuitcaseTagId, HTMLButtonElement | null>>;
  onClickClosedSuitcase: () => void;
  onSelectTag: (tag: SuitcaseTagId) => void;
  onLidOpenRatioChange?: (isVisible: boolean) => void;
}

const BRASS_COLOR = '#D2A657';
const DARK_BRASS_COLOR = '#9D7430';
const ELASTIC_STRAP_COLOR = '#C67D4B';

const PACKING_ARC_GARMENTS: ReadonlyArray<{
  color: string;
  accent: string;
  startX: number;
  endX: number;
  endZ: number;
  phase: number;
}> = [
  { color: '#FAF6EE', accent: '#E2D8C8', startX: -1.1, endX: -0.76, endZ: 0.05, phase: 0.0 },
  { color: '#466A92', accent: '#6C8FB3', startX: 0.9, endX: 0.36, endZ: -0.14, phase: 0.2 },
  { color: '#E5A2A8', accent: '#F2C7CB', startX: -0.5, endX: -0.74, endZ: -0.18, phase: 0.4 },
  { color: '#86AD91', accent: '#A8C8B0', startX: 1.25, endX: 0.34, endZ: 0.14, phase: 0.6 },
  { color: '#D7C2A3', accent: '#EFE2CE', startX: 0.1, endX: 0.48, endZ: -0.05, phase: 0.8 },
];

const PACKING_SPARKLES = Array.from({ length: 8 }, (_, i) => ({
  x: -0.95 + i * 0.27,
  z: -0.28 + (i % 3) * 0.24,
  speed: 1.8 + (i % 3) * 0.4,
  phase: i * 0.75,
}));

function PackingArcGarments3D({
  visible,
  weaveTexture,
}: {
  visible: boolean;
  weaveTexture: THREE.Texture;
}) {
  const itemRefs = useRef<(THREE.Group | null)[]>([]);
  const sparkRefs = useRef<(THREE.Mesh | null)[]>([]);

  useFrame((state) => {
    if (!visible) return;
    const t = state.clock.elapsedTime;

    for (let i = 0; i < PACKING_ARC_GARMENTS.length; i++) {
      const grp = itemRefs.current[i];
      if (!grp) continue;
      const spec = PACKING_ARC_GARMENTS[i];
      const u = (t * 0.44 + spec.phase) % 1;

      const x = THREE.MathUtils.lerp(spec.startX, spec.endX, u);
      const z = THREE.MathUtils.lerp(0.65, spec.endZ, u);
      const y = 0.02 + Math.sin(u * Math.PI) * 1.15 + (1 - u) * 0.22;

      grp.position.set(x, y, z);
      grp.rotation.set(
        (1 - u) * 0.45,
        (1 - u) * (i % 2 === 0 ? 0.6 : -0.6),
        Math.sin(u * Math.PI) * 0.22,
      );

      // Smooth fade-in/shrink-into-place scale at start and end of arc
      const s =
        u < 0.14
          ? u / 0.14
          : u > 0.84
            ? Math.max(0.01, (1 - u) / 0.16)
            : 1;
      grp.scale.setScalar(s);
    }

    for (let i = 0; i < PACKING_SPARKLES.length; i++) {
      const m = sparkRefs.current[i];
      if (!m) continue;
      const sp = PACKING_SPARKLES[i];
      m.position.set(sp.x, 0.42 + Math.sin(t * sp.speed + sp.phase) * 0.22, sp.z);
      m.rotation.y = t * 2.2 + i;
      m.scale.setScalar(0.6 + 0.45 * Math.sin(t * 3.4 + sp.phase));
    }
  });

  if (!visible) return null;

  return (
    <group>
      {PACKING_ARC_GARMENTS.map((spec, idx) => (
        <group
          key={idx}
          ref={(el) => {
            itemRefs.current[idx] = el;
          }}
        >
          <RoundedBox args={[0.42, 0.075, 0.48]} radius={0.022} smoothness={3} castShadow>
            <meshStandardMaterial map={weaveTexture} color={spec.color} roughness={0.82} />
          </RoundedBox>
          <RoundedBox
            args={[0.26, 0.03, 0.12]}
            radius={0.01}
            smoothness={2}
            position={[0, 0.036, -0.14]}
          >
            <meshStandardMaterial color={spec.accent} roughness={0.8} />
          </RoundedBox>
        </group>
      ))}
      {PACKING_SPARKLES.map((_, idx) => (
        <mesh
          key={idx}
          ref={(el) => {
            sparkRefs.current[idx] = el;
          }}
        >
          <octahedronGeometry args={[0.026, 0]} />
          <meshStandardMaterial
            color="#FFE6A3"
            emissive="#FFD16B"
            emissiveIntensity={1.5}
            roughness={0.2}
          />
        </mesh>
      ))}
    </group>
  );
}

const DEFAULT_LEFT_STACK: readonly FoldedGarmentVisual[] = [
  {
    id: 'default-left-1',
    name: 'Áo nền',
    category: 'top',
    colorHex: '#FAF8F5',
    accentHex: '#DFD8CE',
    pattern: 'solid',
    zone: 'left-outfit',
    checked: true,
  },
  {
    id: 'default-left-2',
    name: 'Quần',
    category: 'pants',
    colorHex: '#2D4A6A',
    accentHex: '#4F6C8C',
    pattern: 'solid',
    zone: 'left-outfit',
    checked: true,
  },
];

const DEFAULT_MAIN_STACK: readonly FoldedGarmentVisual[] = [
  {
    id: 'default-main-1',
    name: 'Áo sơ mi',
    category: 'top',
    colorHex: '#D6C7B2',
    accentHex: '#BAA890',
    pattern: 'solid',
    zone: 'main-stack',
    checked: true,
  },
  {
    id: 'default-main-2',
    name: 'Quần tây',
    category: 'pants',
    colorHex: '#1C1917',
    accentHex: '#3E3935',
    pattern: 'solid',
    zone: 'main-stack',
    checked: false,
  },
  {
    id: 'default-main-3',
    name: 'Áo len',
    category: 'top',
    colorHex: '#4B6F50',
    accentHex: '#6D9172',
    pattern: 'solid',
    zone: 'main-stack',
    checked: false,
  },
];

function FoldedShirtBlock({
  item,
  position,
  size,
  rotationY = 0,
  weaveTexture,
  stripedTexture,
  plaidTexture,
  isHighlighted,
  onClick,
}: {
  item: FoldedGarmentVisual;
  position: [number, number, number];
  size: [number, number, number];
  rotationY?: number;
  weaveTexture: THREE.Texture;
  stripedTexture: THREE.Texture;
  plaidTexture: THREE.Texture;
  isHighlighted: boolean;
  onClick: (e: ThreeEvent<MouseEvent>) => void;
}) {
  const [w, h, d] = size;
  const tex =
    item.pattern === 'striped'
      ? stripedTexture
      : item.pattern === 'plaid'
        ? plaidTexture
        : weaveTexture;

  const opacity = item.checked ? 1 : 0.64;
  const liftY = item.checked ? 0 : 0.014;

  return (
    <group
      position={[position[0], position[1] + liftY, position[2]]}
      rotation={[0, rotationY, 0]}
      onClick={onClick}
    >
      {/* Main soft folded garment body */}
      <RoundedBox args={[w, h, d]} radius={0.036} smoothness={4} castShadow receiveShadow>
        <meshStandardMaterial
          map={tex}
          color={item.colorHex}
          roughness={0.86}
          metalness={0.02}
          transparent={!item.checked}
          opacity={opacity}
          emissive={isHighlighted ? '#C67D4B' : '#000000'}
          emissiveIntensity={isHighlighted ? 0.14 : 0}
        />
      </RoundedBox>

      {/* Subtle folded hem / collar accent strip */}
      <RoundedBox
        args={[w * 0.62, h * 0.36, d * 0.24]}
        radius={0.018}
        smoothness={3}
        position={[0, h * 0.42, -d * 0.28]}
        castShadow
      >
        <meshStandardMaterial
          color={item.accentHex}
          roughness={0.82}
          transparent={!item.checked}
          opacity={opacity}
        />
      </RoundedBox>
    </group>
  );
}

function KnitRollCylinder({
  item,
  position,
  weaveTexture,
  onClick,
}: {
  item: FoldedGarmentVisual;
  position: [number, number, number];
  weaveTexture: THREE.Texture;
  onClick: (e: ThreeEvent<MouseEvent>) => void;
}) {
  const opacity = item.checked ? 1 : 0.66;
  return (
    <group
      position={[position[0], position[1] + (item.checked ? 0 : 0.01), position[2]]}
      rotation={[0, 0, Math.PI / 2]}
      onClick={onClick}
    >
      <mesh castShadow receiveShadow>
        <cylinderGeometry args={[0.095, 0.095, 0.34, 20]} />
        <meshStandardMaterial
          map={weaveTexture}
          color={item.colorHex}
          roughness={0.9}
          transparent={!item.checked}
          opacity={opacity}
        />
      </mesh>
      {/* Spiral fold end-cap */}
      <mesh position={[0, 0.172, 0]} rotation={[-Math.PI / 2, 0, 0]}>
        <ringGeometry args={[0.028, 0.068, 18]} />
        <meshStandardMaterial
          color={item.accentHex}
          roughness={0.85}
          side={THREE.DoubleSide}
          transparent={!item.checked}
          opacity={opacity}
        />
      </mesh>
    </group>
  );
}

function OrbitingSuitcaseGarments3D({
  isOrbiting,
  lidOpenRef,
  items,
  weaveTexture,
  stripedTexture,
  plaidTexture,
}: {
  isOrbiting: boolean;
  lidOpenRef: RefObject<number>;
  items: readonly FoldedGarmentVisual[];
  weaveTexture: THREE.Texture;
  stripedTexture: THREE.Texture;
  plaidTexture: THREE.Texture;
}) {
  const containerRef = useRef<THREE.Group>(null);
  const itemRefs = useRef<(THREE.Group | null)[]>([]);
  const sparkRefs = useRef<(THREE.Mesh | null)[]>([]);
  const orbitProgressRef = useRef(0);

  const displayItems = useMemo(() => items.slice(0, 7), [items]);

  useFrame((state, delta) => {
    const dt = Math.min(delta, 0.05);
    const t = state.clock.elapsedTime;
    const targetProgress = isOrbiting ? lidOpenRef.current : 0;
    const progress = THREE.MathUtils.damp(orbitProgressRef.current, targetProgress, 3.6, dt);
    orbitProgressRef.current = progress;

    if (containerRef.current) {
      containerRef.current.visible = progress > 0.015;
    }
    if (progress <= 0.015) return;

    const count = Math.max(1, displayItems.length);
    for (let i = 0; i < displayItems.length; i++) {
      const grp = itemRefs.current[i];
      if (!grp) continue;

      // Subtle staggered emergence out of the compartments
      const stagger = i * 0.06;
      const f = THREE.MathUtils.clamp((progress - stagger) / Math.max(0.25, 1 - stagger), 0, 1);
      const eased = f * f * (3 - 2 * f);

      const homeX = i % 2 === 0 ? -0.76 : 0.36;
      const homeY = -0.05;
      const homeZ = i % 3 === 0 ? 0.3 : -0.1;

      const baseAngle = (i / count) * Math.PI * 2;
      const angle = baseAngle + t * 0.24;
      const rx = 2.08 + (i % 3) * 0.14;
      const rz = 1.18 + (i % 2) * 0.18;
      const targetX = Math.cos(angle) * rx;
      const targetZ = Math.sin(angle) * rz;
      const targetY = 0.56 + (i % 3) * 0.22 + Math.sin(t * 1.45 + i * 1.1) * 0.12;

      // Arc upward as garments emerge from inside the open suitcase
      const popArc = Math.sin(eased * Math.PI) * 0.58;
      grp.position.set(
        THREE.MathUtils.lerp(homeX, targetX, eased),
        THREE.MathUtils.lerp(homeY, targetY, eased) + popArc,
        THREE.MathUtils.lerp(homeZ, targetZ, eased),
      );
      grp.rotation.set(
        Math.sin(t * 1.2 + i) * 0.24 * eased,
        -angle + Math.PI * 0.5,
        Math.cos(t * 1.1 + i) * 0.18 * eased,
      );
      grp.scale.setScalar(0.32 + eased * 0.68);
    }

    for (let i = 0; i < 10; i++) {
      const m = sparkRefs.current[i];
      if (!m) continue;
      const spAngle = (i / 10) * Math.PI * 2 + t * 0.32;
      m.position.set(
        Math.cos(spAngle) * (1.85 + (i % 2) * 0.35),
        0.52 + Math.sin(t * 1.8 + i) * 0.28,
        Math.sin(spAngle) * 1.15,
      );
      m.rotation.y = t * 2.0 + i;
      m.scale.setScalar(progress * (0.55 + 0.4 * Math.sin(t * 3.2 + i)));
    }
  });

  return (
    <group ref={containerRef} visible={false}>
      {displayItems.map((item, idx) => {
        const tex =
          item.pattern === 'striped'
            ? stripedTexture
            : item.pattern === 'plaid'
              ? plaidTexture
              : weaveTexture;
        const isRoll = item.zone === 'knit-roll' || idx % 3 === 2;
        return (
          <group
            key={`orbit-${item.id}`}
            ref={(el) => {
              itemRefs.current[idx] = el;
            }}
          >
            {isRoll ? (
              <group rotation={[0, 0, Math.PI / 2]}>
                <mesh castShadow>
                  <cylinderGeometry args={[0.088, 0.088, 0.32, 18]} />
                  <meshStandardMaterial map={tex} color={item.colorHex} roughness={0.88} />
                </mesh>
                <mesh position={[0, 0.162, 0]} rotation={[-Math.PI / 2, 0, 0]}>
                  <ringGeometry args={[0.025, 0.062, 16]} />
                  <meshStandardMaterial color={item.accentHex} roughness={0.85} side={THREE.DoubleSide} />
                </mesh>
              </group>
            ) : (
              <group>
                <RoundedBox args={[0.38, 0.072, 0.44]} radius={0.024} smoothness={3} castShadow>
                  <meshStandardMaterial map={tex} color={item.colorHex} roughness={0.84} />
                </RoundedBox>
                <RoundedBox
                  args={[0.24, 0.028, 0.1]}
                  radius={0.012}
                  smoothness={2}
                  position={[0, 0.036, -0.13]}
                >
                  <meshStandardMaterial color={item.accentHex} roughness={0.8} />
                </RoundedBox>
              </group>
            )}
          </group>
        );
      })}
      {Array.from({ length: 10 }, (_, idx) => (
        <mesh
          key={`orbit-sp-${idx}`}
          ref={(el) => {
            sparkRefs.current[idx] = el;
          }}
        >
          <octahedronGeometry args={[0.024, 0]} />
          <meshStandardMaterial
            color="#FFE7A8"
            emissive="#FFD16B"
            emissiveIntensity={1.4}
            roughness={0.2}
          />
        </mesh>
      ))}
    </group>
  );
}

function AtelierTrunkScene({
  mode,
  isLidOpen,
  drawerOpen,
  activeTag,
  destination,
  country,
  tempLabel,
  conceptLabel,
  foldedItems,
  checkedCount,
  totalCount,
  strapTightness,
  tagElementsRef,
  onClickClosedSuitcase,
  onSelectTag,
  onLidOpenRatioChange,
}: TravelSuitcase3DCanvasProps) {
  const { size, viewport, camera } = useThree();

  const rootRef = useRef<THREE.Group>(null);
  const lidPivotRef = useRef<THREE.Group>(null);
  const luggageTagRef = useRef<THREE.Group>(null);
  const seamGlowRef = useRef<THREE.MeshStandardMaterial>(null);
  const seamLightRef = useRef<THREE.PointLight>(null);

  const journeyAnchorRef = useRef<THREE.Group>(null);
  const daysAnchorRef = useRef<THREE.Group>(null);
  const packingAnchorRef = useRef<THREE.Group>(null);
  const roomAnchorRef = useRef<THREE.Group>(null);

  const lastNotifiedOpenRef = useRef<boolean>(false);
  const lidOpenRatioRef = useRef(0);
  const projectedVec = useMemo(() => new THREE.Vector3(), []);

  // Procedural textures
  const linenTex = useMemo(() => createLinenShellTexture(), []);
  const leatherTex = useMemo(() => createLeatherTexture('#9A582F'), []);
  const darkLeatherTex = useMemo(() => createLeatherTexture('#754020'), []);
  const liningTex = useMemo(() => createLiningStripeTexture(), []);
  const weaveTex = useMemo(() => createFabricWeaveTexture('solid'), []);
  const stripedTex = useMemo(() => createFabricWeaveTexture('striped'), []);
  const plaidTex = useMemo(() => createFabricWeaveTexture('plaid'), []);

  const postcardTex = useMemo(
    () =>
      createDestinationPostcardTexture(
        destination || 'Chuyến đi mới',
        country,
        tempLabel,
        conceptLabel,
      ),
    [destination, country, tempLabel, conceptLabel],
  );

  const outerStickerTex = useMemo(
    () => createOuterStickerTexture(destination || 'Atelier'),
    [destination],
  );

  const luggageTagTex = useMemo(
    () =>
      createLuggageTagTexture(
        destination || 'Travel',
        totalCount > 0 ? `${checkedCount}/${totalCount} MÓN` : 'MỜI BẠN',
      ),
    [destination, checkedCount, totalCount],
  );

  useEffect(() => {
    return () => {
      linenTex.dispose();
      leatherTex.dispose();
      darkLeatherTex.dispose();
      liningTex.dispose();
      weaveTex.dispose();
      stripedTex.dispose();
      plaidTex.dispose();
    };
  }, [linenTex, leatherTex, darkLeatherTex, liningTex, weaveTex, stripedTex, plaidTex]);

  useEffect(() => {
    return () => {
      postcardTex.dispose();
    };
  }, [postcardTex]);

  useEffect(() => {
    return () => {
      outerStickerTex.dispose();
    };
  }, [outerStickerTex]);

  useEffect(() => {
    return () => {
      document.body.style.cursor = '';
      luggageTagTex.dispose();
    };
  }, [luggageTagTex]);

  const leftItems = useMemo(() => {
    const list = foldedItems.filter((i) => i.zone === 'left-outfit');
    return list.length > 0 ? list : DEFAULT_LEFT_STACK;
  }, [foldedItems]);

  const mainStackItems = useMemo(() => {
    const list = foldedItems.filter((i) => i.zone === 'main-stack');
    return list.length > 0 ? list : DEFAULT_MAIN_STACK;
  }, [foldedItems]);

  const knitRolls = useMemo(
    () => foldedItems.filter((i) => i.zone === 'knit-roll').slice(0, 3),
    [foldedItems],
  );

  const pouchItems = useMemo(
    () => foldedItems.filter((i) => i.zone === 'accessory-pouch').slice(0, 2),
    [foldedItems],
  );

  const orbitingItems = useMemo(
    () => [...leftItems.slice(0, 2), ...mainStackItems.slice(0, 3), ...knitRolls.slice(0, 2)],
    [leftItems, mainStackItems, knitRolls],
  );

  const targetShiftX = useMemo(() => {
    if (!drawerOpen) return 0;
    return viewport.width > 5.4 ? -0.78 : 0;
  }, [drawerOpen, viewport.width]);

  const targetLidAngle =
    mode === 'open' && isLidOpen
      ? -Math.PI * 0.57
      : mode === 'generating'
        ? -Math.PI * 0.42
        : 0;

  useFrame((state, delta) => {
    const t = state.clock.elapsedTime;
    const clampedDelta = Math.min(delta, 0.05);

    if (rootRef.current) {
      rootRef.current.position.x = THREE.MathUtils.damp(
        rootRef.current.position.x,
        targetShiftX,
        6,
        clampedDelta,
      );

      if (mode === 'generating') {
        rootRef.current.position.y = Math.sin(t * 2.8) * 0.014;
        rootRef.current.rotation.z = THREE.MathUtils.damp(
          rootRef.current.rotation.z,
          Math.sin(t * 2.1) * 0.008,
          6,
          clampedDelta,
        );
      } else {
        rootRef.current.position.y = THREE.MathUtils.damp(
          rootRef.current.position.y,
          Math.sin(t * 1.4) * 0.012,
          5,
          clampedDelta,
        );
        rootRef.current.rotation.z = THREE.MathUtils.damp(
          rootRef.current.rotation.z,
          0,
          6,
          clampedDelta,
        );
      }
    }

    if (lidPivotRef.current) {
      lidPivotRef.current.rotation.x = THREE.MathUtils.damp(
        lidPivotRef.current.rotation.x,
        targetLidAngle,
        5.5,
        clampedDelta,
      );

      const openRatio = Math.abs(lidPivotRef.current.rotation.x) / (Math.PI * 0.57);
      lidOpenRatioRef.current = THREE.MathUtils.clamp(openRatio, 0, 1);
      const isVisible = mode === 'open' && isLidOpen && openRatio >= 0.35;
      if (isVisible !== lastNotifiedOpenRef.current) {
        lastNotifiedOpenRef.current = isVisible;
        onLidOpenRatioChange?.(isVisible);
      }
    }

    if (luggageTagRef.current) {
      luggageTagRef.current.rotation.z = Math.sin(t * 1.8) * 0.055;
      luggageTagRef.current.rotation.x = Math.cos(t * 1.3) * 0.03;
    }

    if (seamGlowRef.current && seamLightRef.current) {
      const targetGlow = mode === 'generating' ? 1.4 + Math.sin(t * 6) * 0.55 : 0;
      seamGlowRef.current.emissiveIntensity = THREE.MathUtils.damp(
        seamGlowRef.current.emissiveIntensity,
        targetGlow,
        7,
        clampedDelta,
      );
      seamLightRef.current.intensity = THREE.MathUtils.damp(
        seamLightRef.current.intensity,
        mode === 'generating' ? 2.1 + Math.sin(t * 6) * 0.8 : 0,
        7,
        clampedDelta,
      );
    }

    // Project 4 anchor positions to DOM tag buttons at 60fps without React setState
    const elements = tagElementsRef.current;
    if (elements) {
      const pairs: readonly [SuitcaseTagId, THREE.Group | null][] = [
        ['journey', journeyAnchorRef.current],
        ['days', daysAnchorRef.current],
        ['packing', packingAnchorRef.current],
        ['room', roomAnchorRef.current],
      ];

      for (const [id, anchor] of pairs) {
        const el = elements[id];
        if (!el || !anchor) continue;
        anchor.getWorldPosition(projectedVec);
        projectedVec.project(camera);

        const rawX = (projectedVec.x * 0.5 + 0.5) * size.width;
        const rawY = (-projectedVec.y * 0.5 + 0.5) * size.height;

        const padX = Math.min(115, size.width * 0.16);
        const clampedX = Math.max(padX, Math.min(size.width - padX, rawX));
        const clampedY = Math.max(58, Math.min(size.height - 64, rawY));

        el.style.transform = `translate3d(${clampedX.toFixed(1)}px, ${clampedY.toFixed(1)}px, 0) translate(-50%, -50%)`;
      }
    }
  });

  const handleShellClick = (e: ThreeEvent<MouseEvent>) => {
    if (mode === 'empty') {
      e.stopPropagation();
      onClickClosedSuitcase();
    }
  };

  const handleTagClick = (tag: SuitcaseTagId) => (e: ThreeEvent<MouseEvent>) => {
    if (mode !== 'open') return;
    e.stopPropagation();
    onSelectTag(tag);
  };

  const setPointerCursor = (active: boolean) => (e: ThreeEvent<PointerEvent>) => {
    if (!active) return;
    e.stopPropagation();
    document.body.style.cursor = 'pointer';
  };

  const clearPointerCursor = () => {
    document.body.style.cursor = '';
  };

  const leftTopY = (Math.min(3, leftItems.length) - 1) * 0.105 + 0.068;
  const mainTopY = (Math.min(5, mainStackItems.length) - 1) * 0.082 + 0.064;
  const mainStrapY = mainTopY + (1 - strapTightness) * 0.032;

  return (
    <>
      <ambientLight intensity={0.85} color="#FFF8EE" />
      <hemisphereLight args={['#FFFDF9', '#D8C7B2', 0.65]} />
      <directionalLight
        position={[4.2, 6.4, 4.6]}
        intensity={1.55}
        color="#FFF5E6"
        castShadow
        shadow-mapSize-width={1024}
        shadow-mapSize-height={1024}
        shadow-camera-near={1}
        shadow-camera-far={16}
        shadow-camera-left={-3}
        shadow-camera-right={3}
        shadow-camera-top={3}
        shadow-camera-bottom={-3}
      />
      <directionalLight position={[-4, 3.2, -2]} intensity={0.55} color="#FFE8D4" />

      <group ref={rootRef} position={[0, 0, 0]}>
        {/* ==================== TRUNK BASE ==================== */}
        <group
          position={[0, -0.05, 0]}
          onClick={handleShellClick}
          onPointerOver={setPointerCursor(mode === 'empty')}
          onPointerOut={clearPointerCursor}
        >
          {/* Outer bottom slab */}
          <RoundedBox args={[2.76, 0.1, 1.8]} radius={0.03} smoothness={3} position={[0, -0.34, 0]} castShadow receiveShadow>
            <meshStandardMaterial map={linenTex} roughness={0.88} />
          </RoundedBox>

          {/* Interior striped floor */}
          <mesh position={[0, -0.285, 0]} rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
            <planeGeometry args={[2.6, 1.64]} />
            <meshStandardMaterial map={liningTex} roughness={0.92} />
          </mesh>

          {/* Front, Back, Left, Right Trunk Walls */}
          {/* Front wall */}
          <mesh position={[0, 0.02, 0.86]} castShadow receiveShadow>
            <boxGeometry args={[2.76, 0.66, 0.08]} />
            <meshStandardMaterial map={linenTex} roughness={0.86} />
          </mesh>
          <mesh position={[0, 0.02, 0.818]} rotation={[0, Math.PI, 0]} receiveShadow>
            <planeGeometry args={[2.6, 0.62]} />
            <meshStandardMaterial map={liningTex} roughness={0.92} />
          </mesh>

          {/* Back wall */}
          <mesh position={[0, 0.02, -0.86]} castShadow receiveShadow>
            <boxGeometry args={[2.76, 0.66, 0.08]} />
            <meshStandardMaterial map={linenTex} roughness={0.86} />
          </mesh>
          <mesh position={[0, 0.02, -0.818]} receiveShadow>
            <planeGeometry args={[2.6, 0.62]} />
            <meshStandardMaterial map={liningTex} roughness={0.92} />
          </mesh>

          {/* Leather rim trim along top lip of base walls */}
          <mesh position={[0, 0.352, 0.86]}>
            <boxGeometry args={[2.76, 0.018, 0.084]} />
            <meshStandardMaterial map={darkLeatherTex} roughness={0.52} />
          </mesh>
          <mesh position={[0, 0.352, -0.86]}>
            <boxGeometry args={[2.76, 0.018, 0.084]} />
            <meshStandardMaterial map={darkLeatherTex} roughness={0.52} />
          </mesh>
          <mesh position={[-1.34, 0.352, 0]}>
            <boxGeometry args={[0.084, 0.018, 1.78]} />
            <meshStandardMaterial map={darkLeatherTex} roughness={0.52} />
          </mesh>
          <mesh position={[1.34, 0.352, 0]}>
            <boxGeometry args={[0.084, 0.018, 1.78]} />
            <meshStandardMaterial map={darkLeatherTex} roughness={0.52} />
          </mesh>

          {/* 2 Antique Brass Back Hinges */}
          {[-0.78, 0.78].map((hx) => (
            <RoundedBox
              key={`hinge-${hx}`}
              args={[0.16, 0.08, 0.032]}
              radius={0.01}
              position={[hx, 0.35, -0.905]}
              castShadow
            >
              <meshStandardMaterial color={BRASS_COLOR} metalness={0.8} roughness={0.28} />
            </RoundedBox>
          ))}

          {/* Left wall */}
          <mesh position={[-1.34, 0.02, 0]} castShadow receiveShadow>
            <boxGeometry args={[0.08, 0.66, 1.78]} />
            <meshStandardMaterial map={linenTex} roughness={0.86} />
          </mesh>
          <mesh position={[-1.298, 0.02, 0]} rotation={[0, Math.PI / 2, 0]} receiveShadow>
            <planeGeometry args={[1.64, 0.62]} />
            <meshStandardMaterial map={liningTex} roughness={0.92} />
          </mesh>

          {/* Right wall */}
          <mesh position={[1.34, 0.02, 0]} castShadow receiveShadow>
            <boxGeometry args={[0.08, 0.66, 1.78]} />
            <meshStandardMaterial map={linenTex} roughness={0.86} />
          </mesh>
          <mesh position={[1.298, 0.02, 0]} rotation={[0, -Math.PI / 2, 0]} receiveShadow>
            <planeGeometry args={[1.64, 0.62]} />
            <meshStandardMaterial map={liningTex} roughness={0.92} />
          </mesh>

          {/* Leather base straps (front & side wrapping) + Brass studs */}
          {[-0.78, 0.78].map((sx) => (
            <group key={sx} position={[sx, 0.01, 0.905]}>
              <mesh castShadow>
                <boxGeometry args={[0.14, 0.67, 0.022]} />
                <meshStandardMaterial map={leatherTex} roughness={0.55} />
              </mesh>
              {[-0.22, -0.04, 0.14].map((sy, sIdx) => (
                <mesh key={sIdx} position={[0, sy, 0.015]}>
                  <sphereGeometry args={[0.016, 10, 10]} />
                  <meshStandardMaterial color={BRASS_COLOR} metalness={0.86} roughness={0.22} />
                </mesh>
              ))}
            </group>
          ))}

          {/* 4 Leather Corner Guards */}
          {[
            [-1.34, -0.34, 0.86],
            [1.34, -0.34, 0.86],
            [-1.34, -0.34, -0.86],
            [1.34, -0.34, -0.86],
          ].map(([cx, cy, cz], idx) => (
            <RoundedBox
              key={idx}
              args={[0.14, 0.14, 0.14]}
              radius={0.025}
              position={[cx, cy, cz]}
              castShadow
            >
              <meshStandardMaterial map={darkLeatherTex} roughness={0.5} />
            </RoundedBox>
          ))}

          {/* Brass Front Latches */}
          {[-0.78, 0.78].map((lx) => (
            <group key={lx} position={[lx, 0.28, 0.92]}>
              <RoundedBox args={[0.15, 0.14, 0.035]} radius={0.012} castShadow>
                <meshStandardMaterial color={BRASS_COLOR} metalness={0.78} roughness={0.28} />
              </RoundedBox>
              <mesh position={[0, -0.02, 0.02]}>
                <boxGeometry args={[0.05, 0.06, 0.015]} />
                <meshStandardMaterial color={DARK_BRASS_COLOR} metalness={0.82} roughness={0.32} />
              </mesh>
            </group>
          ))}

          {/* Front Sculpted Leather Carry Handle */}
          <group position={[0, 0.12, 0.92]}>
            {[-0.24, 0.24].map((hx) => (
              <mesh key={hx} position={[hx, 0, 0]} castShadow>
                <boxGeometry args={[0.06, 0.08, 0.035]} />
                <meshStandardMaterial color={BRASS_COLOR} metalness={0.75} roughness={0.3} />
              </mesh>
            ))}
            <RoundedBox args={[0.46, 0.065, 0.07]} radius={0.025} position={[0, -0.015, 0.045]} castShadow>
              <meshStandardMaterial map={darkLeatherTex} roughness={0.48} />
            </RoundedBox>
          </group>

          {/* Hanging Leather Luggage Tag beside front handle */}
          <group
            ref={luggageTagRef}
            position={[0.44, 0.1, 0.94]}
            onClick={handleTagClick('room')}
            onPointerOver={setPointerCursor(mode === 'open')}
            onPointerOut={clearPointerCursor}
          >
            {/* Brass ring */}
            <mesh position={[0, 0.03, 0]}>
              <torusGeometry args={[0.032, 0.008, 10, 20]} />
              <meshStandardMaterial color={BRASS_COLOR} metalness={0.8} roughness={0.26} />
            </mesh>
            {/* Tag body */}
            <mesh position={[0, -0.15, 0.01]} rotation={[0, 0, -0.08]} castShadow>
              <boxGeometry args={[0.2, 0.3, 0.018]} />
              <meshStandardMaterial map={luggageTagTex} roughness={0.55} />
            </mesh>
            <group ref={roomAnchorRef} position={[0.42, -0.24, 0.16]} />
          </group>

          {/* Seam Amber Glow (only visible while AI is generating) */}
          <mesh position={[0, 0.34, 0.88]}>
            <boxGeometry args={[2.56, 0.025, 0.03]} />
            <meshStandardMaterial
              ref={seamGlowRef}
              color="#FFD9A0"
              emissive="#E5984B"
              emissiveIntensity={0}
              roughness={0.3}
            />
          </mesh>
          <pointLight
            ref={seamLightRef}
            position={[0, 0.45, 0.85]}
            color="#FFC878"
            intensity={0}
            distance={3.6}
          />

          {/* 5 Folded 3D Garments arcing smoothly into the ajar suitcase during AI packing */}
          <PackingArcGarments3D visible={mode === 'generating'} weaveTexture={weaveTex} />

          {/* Folded 3D Garments & Knit Rolls floating out & orbiting around the open suitcase */}
          <OrbitingSuitcaseGarments3D
            isOrbiting={mode === 'open' && isLidOpen}
            lidOpenRef={lidOpenRatioRef}
            items={orbitingItems}
            weaveTexture={weaveTex}
            stripedTexture={stripedTex}
            plaidTexture={plaidTex}
          />

          {/* ==================== INTERIOR: LEFT COMPARTMENT (Lịch đồ từng ngày) ==================== */}
          {/* Fabric divider wall */}
          <mesh position={[-0.22, -0.04, 0]} castShadow receiveShadow>
            <boxGeometry args={[0.035, 0.48, 1.62]} />
            <meshStandardMaterial map={leatherTex} roughness={0.75} />
          </mesh>

          <group
            position={[-0.76, -0.22, 0]}
            onClick={handleTagClick('days')}
            onPointerOver={setPointerCursor(mode === 'open')}
            onPointerOut={clearPointerCursor}
          >
            {leftItems.slice(0, 3).map((item, idx) => (
              <FoldedShirtBlock
                key={item.id}
                item={item}
                position={[0, idx * 0.105, idx === 1 ? 0.03 : 0]}
                size={[0.88, 0.095, 1.18 - idx * 0.08]}
                rotationY={idx === 1 ? 0.03 : -0.02}
                weaveTexture={weaveTex}
                stripedTexture={stripedTex}
                plaidTexture={plaidTex}
                isHighlighted={activeTag === 'days'}
                onClick={handleTagClick('days')}
              />
            ))}

            {/* Soft linen ribbon holding the left outfit stack cleanly on top */}
            <mesh position={[0, leftTopY, 0]} castShadow>
              <boxGeometry args={[0.9, 0.018, 0.09]} />
              <meshStandardMaterial color={ELASTIC_STRAP_COLOR} roughness={0.65} />
            </mesh>
            <group ref={daysAnchorRef} position={[-0.14, 0.44, -0.46]} />
          </group>

          {/* ==================== INTERIOR: MAIN COMPARTMENT (Ngăn xếp đồ) ==================== */}
          <group
            position={[0.53, -0.22, 0]}
            onClick={handleTagClick('packing')}
            onPointerOver={setPointerCursor(mode === 'open')}
            onPointerOut={clearPointerCursor}
          >
            {/* Main Folded Clothes Stack */}
            {mainStackItems.slice(0, 5).map((item, idx) => (
              <FoldedShirtBlock
                key={item.id}
                item={item}
                position={[-0.18, idx * 0.082, -0.18]}
                size={[0.84, 0.078, 0.96 - idx * 0.03]}
                rotationY={idx % 2 === 0 ? 0.02 : -0.025}
                weaveTexture={weaveTex}
                stripedTexture={stripedTex}
                plaidTexture={plaidTex}
                isHighlighted={activeTag === 'packing'}
                onClick={handleTagClick('packing')}
              />
            ))}

            {/* Front Rolled Knit Cylinders */}
            {knitRolls.map((item, idx) => (
              <KnitRollCylinder
                key={item.id}
                item={item}
                position={[-0.42 + idx * 0.34, 0.08, 0.56]}
                weaveTexture={weaveTex}
                onClick={handleTagClick('packing')}
              />
            ))}

            {/* Corner Linen Accessory Pouch (Shoes / Accessories) */}
            <group position={[0.48, 0.09, -0.12]} onClick={handleTagClick('packing')}>
              <RoundedBox args={[0.38, 0.18, 0.95]} radius={0.04} smoothness={3} castShadow receiveShadow>
                <meshStandardMaterial
                  color={pouchItems[0]?.colorHex ?? '#D6C7B2'}
                  map={weaveTex}
                  roughness={0.85}
                />
              </RoundedBox>
              <mesh position={[0, 0.095, 0]}>
                <boxGeometry args={[0.04, 0.015, 0.78]} />
                <meshStandardMaterial color={BRASS_COLOR} metalness={0.72} roughness={0.32} />
              </mesh>
            </group>

            {/* Crossed X-Straps + Center Brass Clasp sitting cleanly above the main stack */}
            <group position={[-0.18, mainStrapY, -0.18]}>
              <mesh rotation={[0, 0.58, 0]} castShadow>
                <boxGeometry args={[1.12, 0.016, 0.055]} />
                <meshStandardMaterial color={ELASTIC_STRAP_COLOR} roughness={0.62} />
              </mesh>
              <mesh rotation={[0, -0.58, 0]} castShadow>
                <boxGeometry args={[1.12, 0.016, 0.055]} />
                <meshStandardMaterial color={ELASTIC_STRAP_COLOR} roughness={0.62} />
              </mesh>
              <RoundedBox args={[0.13, 0.032, 0.11]} radius={0.01} position={[0, 0.012, 0]} castShadow>
                <meshStandardMaterial color={BRASS_COLOR} metalness={0.8} roughness={0.25} />
              </RoundedBox>
            </group>

            <group ref={packingAnchorRef} position={[0.18, 0.48, -0.46]} />
          </group>

          {/* ==================== HINGED LID ==================== */}
          <group ref={lidPivotRef} position={[0, 0.35, -0.87]}>
            {/* Lid center offset forward by +0.87 so pivot sits at back hinge */}
            <group position={[0, 0.12, 0.87]}>
              {/* Top outer shell */}
              <RoundedBox args={[2.78, 0.22, 1.82]} radius={0.035} smoothness={3} castShadow receiveShadow>
                <meshStandardMaterial map={linenTex} roughness={0.86} />
              </RoundedBox>

              {/* 4 Dark Leather Top Corner Guards on Lid */}
              {[
                [-1.36, 0.04, 0.88],
                [1.36, 0.04, 0.88],
                [-1.36, 0.04, -0.88],
                [1.36, 0.04, -0.88],
              ].map(([cx, cy, cz], idx) => (
                <RoundedBox
                  key={`lid-corner-${idx}`}
                  args={[0.14, 0.14, 0.14]}
                  radius={0.025}
                  position={[cx, cy, cz]}
                  castShadow
                >
                  <meshStandardMaterial map={darkLeatherTex} roughness={0.5} />
                </RoundedBox>
              ))}

              {/* Outer leather lid straps */}
              {[-0.78, 0.78].map((lx) => (
                <mesh key={lx} position={[lx, 0.005, 0]} castShadow>
                  <boxGeometry args={[0.14, 0.232, 1.84]} />
                  <meshStandardMaterial map={leatherTex} roughness={0.55} />
                </mesh>
              ))}

              {/* Outer vintage destination sticker */}
              <mesh position={[0.38, 0.114, 0.22]} rotation={[-Math.PI / 2, 0, -0.14]}>
                <planeGeometry args={[0.52, 0.52]} />
                <meshStandardMaterial
                  map={outerStickerTex}
                  transparent
                  alphaTest={0.05}
                  roughness={0.7}
                />
              </mesh>

              {/* Inner lid striped lining */}
              <mesh position={[0, -0.112, 0]} rotation={[Math.PI / 2, 0, 0]} receiveShadow>
                <planeGeometry args={[2.62, 1.66]} />
                <meshStandardMaterial map={liningTex} roughness={0.92} />
              </mesh>

              {/* Inner lid lower mesh pocket (near hinge when open) */}
              <group position={[0, -0.122, -0.44]}>
                <mesh rotation={[Math.PI / 2, 0, 0]}>
                  <planeGeometry args={[2.32, 0.54]} />
                  <meshStandardMaterial color="#E6D9C5" roughness={0.9} />
                </mesh>
                <mesh position={[0, -0.008, 0.27]}>
                  <boxGeometry args={[2.32, 0.012, 0.025]} />
                  <meshStandardMaterial color={BRASS_COLOR} metalness={0.72} roughness={0.32} />
                </mesh>
              </group>

              {/* Inner lid Vintage Destination Postcard (Hành trình & AI — upper half when open) */}
              <group
                position={[0, -0.125, 0.28]}
                rotation={[Math.PI / 2, 0, -0.04]}
                onClick={handleTagClick('journey')}
                onPointerOver={setPointerCursor(mode === 'open')}
                onPointerOut={clearPointerCursor}
              >
                <mesh castShadow>
                  <boxGeometry args={[1.34, 0.88, 0.018]} />
                  <meshStandardMaterial map={postcardTex} roughness={0.78} />
                </mesh>
                {/* Brass corner pins */}
                {[
                  [-0.6, 0.37],
                  [0.6, 0.37],
                ].map(([px, py], i) => (
                  <mesh key={i} position={[px, py, 0.012]}>
                    <cylinderGeometry args={[0.022, 0.022, 0.01, 12]} />
                    <meshStandardMaterial color={BRASS_COLOR} metalness={0.82} roughness={0.25} />
                  </mesh>
                ))}
                <group ref={journeyAnchorRef} position={[0.56, -0.34, 0.14]} />
              </group>
            </group>
          </group>
        </group>
      </group>

      <ContactShadows
        position={[0, -0.45, 0]}
        opacity={0.38}
        scale={9}
        blur={2.4}
        far={2.8}
        color="#3D2C1E"
      />

      <OrbitControls
        makeDefault
        enablePan={false}
        enableZoom={false}
        enableDamping
        dampingFactor={0.08}
        minPolarAngle={Math.PI * 0.16}
        maxPolarAngle={Math.PI * 0.43}
        minAzimuthAngle={-Math.PI * 0.3}
        maxAzimuthAngle={Math.PI * 0.3}
        target={[0, 0.32, 0]}
      />
    </>
  );
}

export default function TravelSuitcase3DCanvas(props: TravelSuitcase3DCanvasProps) {
  return (
    <Canvas
      shadows="percentage"
      dpr={[1, 2]}
      camera={{ position: [0.15, 3.45, 5.75], fov: 38 }}
      gl={{ antialias: true, alpha: true, powerPreference: 'high-performance' }}
      className="h-full w-full"
    >
      <AtelierTrunkScene {...props} />
    </Canvas>
  );
}
