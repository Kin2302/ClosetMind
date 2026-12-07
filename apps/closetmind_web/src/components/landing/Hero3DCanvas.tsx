import { Suspense, useEffect, useMemo, useRef } from 'react';
import * as THREE from 'three';
import { Canvas, useFrame, useThree, type ThreeEvent } from '@react-three/fiber';
import { useTexture } from '@react-three/drei';
import {
  HERO_OUTFITS,
  getFloatingCardAnchor,
  type HeroOutfit,
} from './heroOutfits';
import {
  createFairyWingTexture,
  createFloorShadowTexture,
  createMagicCardBackTexture,
  createMagicCardFrontTexture,
  createSparkleTexture,
} from './magicCardTextures';

interface Hero3DCanvasProps {
  activeIndex: number;
  transformNonce: number;
  onSelectOutfit: (index: number) => void;
  onHoverOutfit: (id: string | null) => void;
}

const MODEL_URLS = HERO_OUTFITS.map((o) => o.modelImage);
const CARD_URLS = HERO_OUTFITS.map((o) => o.cardImage);
const SPELL_DURATION = 1.65;
const STARDUST_COUNT = 90;

function easeInOutCubic(t: number): number {
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

const REVEAL_VERTEX_SHADER = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const REVEAL_FRAGMENT_SHADER = /* glsl */ `
  uniform sampler2D uOldTex;
  uniform sampler2D uNewTex;
  uniform float uRevealY;
  uniform float uTime;
  uniform float uActive;
  varying vec2 vUv;

  void main() {
    vec4 oldCol = texture2D(uOldTex, vUv);
    vec4 newCol = texture2D(uNewTex, vUv);

    float wave = sin(vUv.x * 11.0 + uTime * 7.5) * 0.022
               + cos(vUv.x * 19.0 - uTime * 5.0) * 0.010;
    float seamY = uRevealY + wave;

    float mixNew = smoothstep(seamY - 0.055, seamY + 0.055, vUv.y);
    float outAlpha = mix(oldCol.a, newCol.a, mixNew);
    if (outAlpha < 0.08) discard;

    vec3 blendedRgb = mix(oldCol.rgb, newCol.rgb, mixNew);
    if (oldCol.a > 0.02 && newCol.a < 0.02) {
      blendedRgb = oldCol.rgb;
    } else if (newCol.a > 0.02 && oldCol.a < 0.02) {
      blendedRgb = newCol.rgb;
    }

    float dist = abs(vUv.y - seamY);
    float band = exp(-dist * dist * 240.0) * uActive;
    vec3 goldGlow = vec3(1.0, 0.85, 0.56) * band * 0.85;

    gl_FragColor = vec4(blendedRgb + goldGlow, outAlpha);
    #include <colorspace_fragment>
  }
`;

interface MagicTarotCardProps {
  index: number;
  outfit: HeroOutfit;
  frontTexture: THREE.Texture;
  backTexture: THREE.Texture;
  glowTexture: THREE.Texture;
  cardRef: (el: THREE.Group | null) => void;
  auraMatRef: (el: THREE.MeshBasicMaterial | null) => void;
  onSelect: (index: number) => void;
  onHover: (index: number | null) => void;
}

function MagicTarotCard({
  index,
  outfit,
  frontTexture,
  backTexture,
  glowTexture,
  cardRef,
  auraMatRef,
  onSelect,
  onHover,
}: MagicTarotCardProps) {
  const handleOver = (e: ThreeEvent<PointerEvent>) => {
    e.stopPropagation();
    document.body.style.cursor = 'pointer';
    onHover(index);
  };

  const handleOut = (e: ThreeEvent<PointerEvent>) => {
    e.stopPropagation();
    document.body.style.cursor = 'auto';
    onHover(null);
  };

  const handleClick = (e: ThreeEvent<MouseEvent>) => {
    e.stopPropagation();
    onSelect(index);
  };

  return (
    <group
      ref={cardRef}
      onPointerOver={handleOver}
      onPointerOut={handleOut}
      onClick={handleClick}
    >
      {/* Thin Antique Gold Card Rim */}
      <mesh>
        <boxGeometry args={[0.78, 1.24, 0.02]} />
        <meshStandardMaterial
          color={outfit.accentHex}
          roughness={0.35}
          metalness={0.45}
        />
      </mesh>

      {/* Tarot Front Face */}
      <mesh position={[0, 0, 0.012]}>
        <planeGeometry args={[0.75, 1.2]} />
        <meshBasicMaterial map={frontTexture} toneMapped={false} />
      </mesh>

      {/* Tarot Celestial Back Face */}
      <mesh position={[0, 0, -0.012]} rotation-y={Math.PI}>
        <planeGeometry args={[0.75, 1.2]} />
        <meshBasicMaterial map={backTexture} toneMapped={false} />
      </mesh>

      {/* Soft Warm Golden Back Aura */}
      <mesh position={[0, 0, -0.02]}>
        <planeGeometry args={[1.25, 1.75]} />
        <meshBasicMaterial
          ref={auraMatRef}
          map={glowTexture}
          color="#F5C384"
          transparent
          opacity={0.12}
          blending={THREE.AdditiveBlending}
          depthWrite={false}
          side={THREE.DoubleSide}
          toneMapped={false}
        />
      </mesh>
    </group>
  );
}

function HeroStageScene({
  activeIndex,
  transformNonce,
  onSelectOutfit,
  onHoverOutfit,
}: Hero3DCanvasProps) {
  const viewport = useThree((s) => s.viewport);
  const spread = Math.min(1, viewport.width / 4.7);
  const cardScaleBase = Math.min(1, viewport.width / 4.6);

  const modelTextures = useTexture(MODEL_URLS);
  const cardSourceTextures = useTexture(CARD_URLS);

  const floorShadowTex = useMemo(() => createFloorShadowTexture(), []);
  const sparkleTex = useMemo(() => createSparkleTexture(), []);
  const wingTex = useMemo(() => createFairyWingTexture(), []);
  const cardBackTex = useMemo(() => createMagicCardBackTexture(), []);

  const cardFrontTextures = useMemo(
    () =>
      HERO_OUTFITS.map((outfit, i) =>
        createMagicCardFrontTexture(
          outfit,
          cardSourceTextures[i]?.image as CanvasImageSource | undefined,
        ),
      ),
    [cardSourceTextures],
  );

  const revealMaterial = useMemo(
    () =>
      new THREE.ShaderMaterial({
        vertexShader: REVEAL_VERTEX_SHADER,
        fragmentShader: REVEAL_FRAGMENT_SHADER,
        transparent: true,
        depthWrite: true,
        side: THREE.DoubleSide,
        uniforms: {
          uOldTex: { value: modelTextures[0] },
          uNewTex: { value: modelTextures[0] },
          uRevealY: { value: -0.2 },
          uTime: { value: 0 },
          uActive: { value: 0 },
        },
      }),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [],
  );

  useEffect(() => {
    for (const tex of modelTextures) {
      tex.colorSpace = THREE.SRGBColorSpace;
      tex.needsUpdate = true;
    }
    for (const tex of cardSourceTextures) {
      tex.colorSpace = THREE.SRGBColorSpace;
      tex.needsUpdate = true;
    }
  }, [modelTextures, cardSourceTextures]);

  useEffect(() => {
    return () => {
      floorShadowTex.dispose();
      sparkleTex.dispose();
      wingTex.dispose();
      cardBackTex.dispose();
      for (const tex of cardFrontTextures) tex.dispose();
      revealMaterial.dispose();
      document.body.style.cursor = 'auto';
    };
  }, [
    floorShadowTex,
    sparkleTex,
    wingTex,
    cardBackTex,
    cardFrontTextures,
    revealMaterial,
  ]);

  const rigRef = useRef<THREE.Group>(null);
  const modelGroupRef = useRef<THREE.Group>(null);
  const floorRingRef = useRef<THREE.Mesh>(null);
  const cardRefs = useRef<(THREE.Group | null)[]>([]);
  const cardAuraRefs = useRef<(THREE.MeshBasicMaterial | null)[]>([]);

  // Fairy refs
  const fairyGroupRef = useRef<THREE.Group>(null);
  const fairyLeftUpperWingRef = useRef<THREE.Group>(null);
  const fairyRightUpperWingRef = useRef<THREE.Group>(null);
  const fairyLeftLowerWingRef = useRef<THREE.Group>(null);
  const fairyRightLowerWingRef = useRef<THREE.Group>(null);
  const fairyWandStarRef = useRef<THREE.Sprite>(null);
  const fairyLightRef = useRef<THREE.PointLight>(null);

  // Stardust particle system
  const stardustRef = useRef<THREE.Points>(null);
  const stardustMeta = useMemo(() => {
    const positions = new Float32Array(STARDUST_COUNT * 3);
    const velocities = new Float32Array(STARDUST_COUNT * 3);
    const life = new Float32Array(STARDUST_COUNT);
    const maxLife = new Float32Array(STARDUST_COUNT);

    for (let i = 0; i < STARDUST_COUNT; i++) {
      const a = (i / STARDUST_COUNT) * Math.PI * 2;
      const r = 0.7 + (i % 6) * 0.22;
      positions[i * 3] = Math.cos(a) * r;
      positions[i * 3 + 1] = -1.4 + (i % 15) * 0.21;
      positions[i * 3 + 2] = Math.sin(a) * r * 0.45;
      velocities[i * 3] = (Math.sin(i * 1.7) * 0.08);
      velocities[i * 3 + 1] = 0.14 + (i % 5) * 0.03;
      velocities[i * 3 + 2] = (Math.cos(i * 2.3) * 0.08);
      maxLife[i] = 0.7 + (i % 7) * 0.12;
      life[i] = (i % 10) * 0.1;
    }
    return { positions, velocities, life, maxLife, spawnCursor: 0 };
  }, []);

  // Animation state refs (never trigger React re-renders in useFrame)
  const hoveredIndexRef = useRef<number | null>(null);
  const spellProgressRef = useRef(1);
  const summonCardIndexRef = useRef(activeIndex);
  const currentTargetIndexRef = useRef(activeIndex);
  const prevTriggerRef = useRef({ activeIndex, transformNonce });
  const fairyPosRef = useRef(new THREE.Vector3(0, 0, 0));
  const prevFairyPosRef = useRef(new THREE.Vector3(0, 0, 0));

  useEffect(() => {
    const prev = prevTriggerRef.current;
    if (prev.activeIndex === activeIndex && prev.transformNonce === transformNonce) {
      return;
    }
    prevTriggerRef.current = { activeIndex, transformNonce };

    const p = spellProgressRef.current;
    const sweepT = Math.max(0, Math.min(1, (p - 0.3) / 0.48));
    const currentVisibleTex =
      p >= 1 || sweepT > 0.5
        ? modelTextures[currentTargetIndexRef.current]
        : revealMaterial.uniforms.uOldTex.value;

    revealMaterial.uniforms.uOldTex.value = currentVisibleTex;
    revealMaterial.uniforms.uNewTex.value = modelTextures[activeIndex];
    revealMaterial.uniforms.uRevealY.value = 1.15;
    revealMaterial.uniforms.uActive.value = 0;

    currentTargetIndexRef.current = activeIndex;
    summonCardIndexRef.current = activeIndex;
    spellProgressRef.current = 0;
  }, [activeIndex, transformNonce, modelTextures, revealMaterial]);

  const handleCardHover = (idx: number | null) => {
    hoveredIndexRef.current = idx;
    onHoverOutfit(idx !== null ? HERO_OUTFITS[idx].id : null);
  };

  useFrame((state, rawDelta) => {
    const delta = Math.min(rawDelta, 0.05);
    const t = state.clock.elapsedTime;

    // 1. Gentle pointer parallax on rig
    if (rigRef.current) {
      const targetRotY = state.pointer.x * 0.12;
      const targetRotX = -state.pointer.y * 0.045;
      rigRef.current.rotation.y = THREE.MathUtils.lerp(
        rigRef.current.rotation.y,
        targetRotY,
        1 - Math.exp(-6 * delta),
      );
      rigRef.current.rotation.x = THREE.MathUtils.lerp(
        rigRef.current.rotation.x,
        targetRotX,
        1 - Math.exp(-6 * delta),
      );
    }

    // 2. Advance Spell Timeline (0 -> 1 over 1.65s)
    let p = spellProgressRef.current;
    if (p < 1) {
      p = Math.min(1, p + delta / SPELL_DURATION);
      spellProgressRef.current = p;
    }

    // 3. Center Model stands calmly facing forward (NO 360° spin)
    if (modelGroupRef.current) {
      modelGroupRef.current.position.y = 0.02 + Math.sin(t * 1.25) * 0.024;
      modelGroupRef.current.rotation.set(0, 0, 0);
    }

    // Update top-to-bottom magic shader wipe synchronized with Fairy's S-curve sweep
    revealMaterial.uniforms.uTime.value = t;
    if (p < 1) {
      const sweepT = THREE.MathUtils.clamp((p - 0.3) / 0.48, 0, 1);
      revealMaterial.uniforms.uRevealY.value = 1.15 - easeInOutCubic(sweepT) * 1.3;
      const glowEnv =
        p >= 0.26 && p <= 0.84
          ? Math.sin(((p - 0.26) / 0.58) * Math.PI)
          : 0;
      revealMaterial.uniforms.uActive.value = glowEnv;
    } else {
      revealMaterial.uniforms.uRevealY.value = -0.2;
      revealMaterial.uniforms.uActive.value = 0;
    }

    // 4. Floating Tarot Magic Cards
    const rigYaw = rigRef.current ? rigRef.current.rotation.y : 0;
    let summonOriginX = 0;
    let summonOriginY = 0;
    let summonOriginZ = 0.25;

    for (let i = 0; i < HERO_OUTFITS.length; i++) {
      const card = cardRefs.current[i];
      if (!card) continue;

      const [ax, ay, az] = getFloatingCardAnchor(i, spread);
      const phase = i * 2.15;
      const floatX = Math.sin(t * 0.72 + phase) * 0.065;
      const floatY = Math.cos(t * 1.05 + phase) * 0.095;
      const floatZ = Math.sin(t * 0.62 + phase * 0.7) * 0.05;

      let cx = ax + floatX;
      let cy = ay + floatY;
      let cz = az + floatZ;
      let flipY = 0;
      let surgeScale = 1;

      const isSummoningCard = p < 1 && summonCardIndexRef.current === i;
      if (isSummoningCard) {
        const flipT = THREE.MathUtils.clamp(p / 0.32, 0, 1);
        const flipEnv = Math.sin(flipT * Math.PI);
        flipY = easeInOutCubic(flipT) * Math.PI * 2;
        cz += flipEnv * 0.36;
        cy += flipEnv * 0.16;
        surgeScale = 1 + flipEnv * 0.14;
      }

      if (summonCardIndexRef.current === i) {
        summonOriginX = cx;
        summonOriginY = cy;
        summonOriginZ = cz + 0.15;
      }

      card.position.set(cx, cy, cz);
      const baseTiltZ = i === 0 ? 0.06 : i === 1 ? -0.05 : -0.08;
      card.rotation.set(
        Math.sin(t * 0.8 + phase) * 0.04,
        -rigYaw * 0.5 + (i === 0 ? 0.12 : -0.14) + flipY,
        baseTiltZ,
      );

      const isHovered = hoveredIndexRef.current === i;
      const isActive = currentTargetIndexRef.current === i;
      const targetScale =
        cardScaleBase *
        surgeScale *
        (isHovered ? 1.11 : isActive ? 1.04 : 0.96);
      const nextScale = THREE.MathUtils.lerp(
        card.scale.x,
        targetScale,
        1 - Math.exp(-10 * delta),
      );
      card.scale.setScalar(nextScale);

      const auraMat = cardAuraRefs.current[i];
      if (auraMat) {
        const targetAura = isSummoningCard
          ? 0.65
          : isHovered
            ? 0.42
            : isActive
              ? 0.24
              : 0.09;
        auraMat.opacity = THREE.MathUtils.lerp(
          auraMat.opacity,
          targetAura,
          1 - Math.exp(-8 * delta),
        );
      }
    }

    // 5. Luminous Golden Fairy Flight & Wing Flapping (0.16 -> 0.96)
    const fairyActive = p >= 0.15 && p <= 0.97;
    if (fairyGroupRef.current) {
      if (!fairyActive) {
        fairyGroupRef.current.visible = false;
        if (fairyLightRef.current) fairyLightRef.current.intensity = 0;
      } else {
        fairyGroupRef.current.visible = true;
        prevFairyPosRef.current.copy(fairyPosRef.current);

        let fx = summonOriginX;
        let fy = summonOriginY;
        let fz = summonOriginZ;
        let fScale = 1;

        if (p < 0.3) {
          // Launch from summoning Tarot card up to above left shoulder
          const lt = easeInOutCubic((p - 0.15) / 0.15);
          const sx = summonOriginX;
          const sy = summonOriginY;
          const sz = summonOriginZ;
          const tx = -0.95 * spread;
          const ty = 1.48;
          const tz = 0.72;
          fx = THREE.MathUtils.lerp(sx, tx, lt);
          fy = THREE.MathUtils.lerp(sy, ty, lt) + Math.sin(lt * Math.PI) * 0.45;
          fz = THREE.MathUtils.lerp(sz, tz, lt) + Math.sin(lt * Math.PI) * 0.25;
          fScale = THREE.MathUtils.clamp((p - 0.15) / 0.08, 0, 1);
        } else if (p <= 0.78) {
          // Graceful 3D S-curve sweep top-to-bottom synchronized with outfit reveal
          const st = (p - 0.3) / 0.48;
          const eased = easeInOutCubic(st);
          const waveAngle = st * Math.PI * 2.5 + Math.PI * 0.5;
          fx = Math.cos(waveAngle) * 1.02 * spread;
          fy = 1.48 - eased * 2.95;
          fz = 0.65 + Math.sin(waveAngle) * 0.32;
        } else {
          // Graceful exit arc upward and dissolve into stars
          const et = easeInOutCubic((p - 0.78) / 0.19);
          fx = THREE.MathUtils.lerp(0.0, 0.98 * spread, et);
          fy = THREE.MathUtils.lerp(-1.47, 1.05, et);
          fz = THREE.MathUtils.lerp(0.65, 0.42, et);
          fScale = 1 - et;
        }

        fairyPosRef.current.set(fx, fy, fz);
        fairyGroupRef.current.position.copy(fairyPosRef.current);
        fairyGroupRef.current.scale.setScalar(Math.max(0.01, fScale));

        // Bank into flight direction
        const vx = fx - prevFairyPosRef.current.x;
        const vy = fy - prevFairyPosRef.current.y;
        fairyGroupRef.current.rotation.z = THREE.MathUtils.clamp(-vx * 2.2, -0.45, 0.45);
        fairyGroupRef.current.rotation.x = THREE.MathUtils.clamp(vy * 1.2, -0.35, 0.35);

        // Rapid butterfly wing flapping
        const flapUpper = Math.sin(t * 28.0) * 0.72;
        const flapLower = Math.sin(t * 28.0 - 0.35) * 0.58;
        if (fairyLeftUpperWingRef.current) {
          fairyLeftUpperWingRef.current.rotation.y = Math.PI - (0.35 + flapUpper);
        }
        if (fairyRightUpperWingRef.current) {
          fairyRightUpperWingRef.current.rotation.y = 0.35 + flapUpper;
        }
        if (fairyLeftLowerWingRef.current) {
          fairyLeftLowerWingRef.current.rotation.y = Math.PI - (0.32 + flapLower);
        }
        if (fairyRightLowerWingRef.current) {
          fairyRightLowerWingRef.current.rotation.y = 0.32 + flapLower;
        }
        if (fairyWandStarRef.current) {
          fairyWandStarRef.current.material.rotation = t * 4.5;
        }
        if (fairyLightRef.current) {
          fairyLightRef.current.position.set(fx, fy, fz + 0.2);
          fairyLightRef.current.intensity = 2.8 * fScale;
        }
      }
    }

    // 6. Floor Ring subtle spell pulse
    if (floorRingRef.current) {
      const spellPulse =
        p < 1 ? Math.sin(p * Math.PI) * 0.12 : 0;
      floorRingRef.current.scale.setScalar(1 + Math.sin(t * 1.6) * 0.012 + spellPulse);
    }

    // 7. Stardust Particle System (Fairy wand trail + gentle ambient dust)
    if (stardustRef.current) {
      const posAttr = stardustRef.current.geometry.attributes
        .position as THREE.BufferAttribute;
      const arr = posAttr.array as Float32Array;

      if (fairyActive) {
        // Emit 3 particles per frame from fairy wand tip
        const wandWorldX = fairyPosRef.current.x + 0.18;
        const wandWorldY = fairyPosRef.current.y + 0.08;
        const wandWorldZ = fairyPosRef.current.z + 0.08;
        for (let s = 0; s < 3; s++) {
          const idx = stardustMeta.spawnCursor % STARDUST_COUNT;
          stardustMeta.spawnCursor++;
          const jitterA = t * 13.7 + s * 2.1 + idx;
          arr[idx * 3] = wandWorldX + Math.cos(jitterA) * 0.06;
          arr[idx * 3 + 1] = wandWorldY + Math.sin(jitterA) * 0.06;
          arr[idx * 3 + 2] = wandWorldZ + Math.sin(jitterA * 1.3) * 0.05;
          stardustMeta.velocities[idx * 3] = Math.cos(jitterA) * 0.28;
          stardustMeta.velocities[idx * 3 + 1] = 0.18 + Math.abs(Math.sin(jitterA)) * 0.22;
          stardustMeta.velocities[idx * 3 + 2] = Math.sin(jitterA) * 0.22;
          stardustMeta.life[idx] = 0;
        }
      }

      for (let i = 0; i < STARDUST_COUNT; i++) {
        stardustMeta.life[i] += delta;
        if (stardustMeta.life[i] >= stardustMeta.maxLife[i]) {
          if (!fairyActive) {
            // Respawn as gentle ambient atelier dust mote
            const a = (i / STARDUST_COUNT) * Math.PI * 2 + t * 0.2;
            const r = 0.72 + (i % 6) * 0.24;
            arr[i * 3] = Math.cos(a) * r * spread;
            arr[i * 3 + 1] = -1.45;
            arr[i * 3 + 2] = Math.sin(a) * r * 0.45;
            stardustMeta.velocities[i * 3] = Math.sin(a) * 0.05;
            stardustMeta.velocities[i * 3 + 1] = 0.22 + (i % 5) * 0.04;
            stardustMeta.velocities[i * 3 + 2] = Math.cos(a) * 0.05;
            stardustMeta.life[i] = 0;
          } else {
            // Park offscreen until next wand emission
            arr[i * 3 + 1] = -99;
            continue;
          }
        }
        arr[i * 3] += stardustMeta.velocities[i * 3] * delta;
        arr[i * 3 + 1] += stardustMeta.velocities[i * 3 + 1] * delta;
        arr[i * 3 + 2] += stardustMeta.velocities[i * 3 + 2] * delta;
        stardustMeta.velocities[i * 3 + 1] -= (fairyActive ? 0.35 : 0.0) * delta;
      }
      posAttr.needsUpdate = true;
    }
  });

  return (
    <group ref={rigRef}>
      {/* Studio Grounding: Soft Contact Shadow + Antique Brass Atelier Ring */}
      <mesh position={[0, -1.72, 0]} rotation-x={-Math.PI / 2}>
        <planeGeometry args={[2.3, 2.3]} />
        <meshBasicMaterial map={floorShadowTex} transparent depthWrite={false} />
      </mesh>

      <mesh ref={floorRingRef} position={[0, -1.71, 0]} rotation-x={-Math.PI / 2}>
        <torusGeometry args={[0.96, 0.011, 12, 64]} />
        <meshStandardMaterial
          color="#C67D4B"
          roughness={0.35}
          metalness={0.55}
          emissive="#C67D4B"
          emissiveIntensity={0.2}
        />
      </mesh>

      {/* Center Studio Model with Cinderella Top-to-Bottom Shader Wipe */}
      <group ref={modelGroupRef} position={[0, 0.02, 0]}>
        <mesh material={revealMaterial}>
          <planeGeometry args={[2.28, 3.42]} />
        </mesh>
      </group>

      {/* 3 Floating Interactive Magic Tarot Cards */}
      {HERO_OUTFITS.map((outfit, index) => (
        <MagicTarotCard
          key={outfit.id}
          index={index}
          outfit={outfit}
          frontTexture={cardFrontTextures[index]}
          backTexture={cardBackTex}
          glowTexture={sparkleTex}
          cardRef={(el) => {
            cardRefs.current[index] = el;
          }}
          auraMatRef={(el) => {
            cardAuraRefs.current[index] = el;
          }}
          onSelect={onSelectOutfit}
          onHover={handleCardHover}
        />
      ))}

      {/* Luminous Golden Atelier Fairy */}
      <group ref={fairyGroupRef} visible={false}>
        {/* Soft Fairy Golden Aura */}
        <sprite scale={[0.95, 0.95, 1]}>
          <spriteMaterial
            map={sparkleTex}
            color="#FFE0AE"
            transparent
            opacity={0.78}
            blending={THREE.AdditiveBlending}
            depthWrite={false}
            toneMapped={false}
          />
        </sprite>

        {/* Luminous Fairy Head */}
        <mesh position={[0, 0.14, 0]}>
          <sphereGeometry args={[0.062, 16, 16]} />
          <meshBasicMaterial color="#FFFDF7" toneMapped={false} />
        </mesh>

        {/* Slender Luminous Gown/Torso */}
        <mesh position={[0, -0.02, 0]}>
          <coneGeometry args={[0.095, 0.25, 16]} />
          <meshBasicMaterial
            color="#FFE2B5"
            transparent
            opacity={0.94}
            toneMapped={false}
          />
        </mesh>

        {/* 4 Real-time Flapping Butterfly Wings (hinged at x = ±0.025) */}
        <group
          ref={fairyRightUpperWingRef}
          position={[0.025, 0.06, -0.02]}
          rotation={[0.1, 0.35, 0.22]}
        >
          <mesh position={[0.16, 0.02, 0]}>
            <planeGeometry args={[0.32, 0.32]} />
            <meshBasicMaterial
              map={wingTex}
              transparent
              opacity={0.92}
              blending={THREE.AdditiveBlending}
              depthWrite={false}
              side={THREE.DoubleSide}
              toneMapped={false}
            />
          </mesh>
        </group>

        <group
          ref={fairyLeftUpperWingRef}
          position={[-0.025, 0.06, -0.02]}
          rotation={[0.1, Math.PI - 0.35, -0.22]}
        >
          <mesh position={[0.16, 0.02, 0]}>
            <planeGeometry args={[0.32, 0.32]} />
            <meshBasicMaterial
              map={wingTex}
              transparent
              opacity={0.92}
              blending={THREE.AdditiveBlending}
              depthWrite={false}
              side={THREE.DoubleSide}
              toneMapped={false}
            />
          </mesh>
        </group>

        <group
          ref={fairyRightLowerWingRef}
          position={[0.022, -0.02, -0.025]}
          rotation={[-0.1, 0.32, -0.28]}
        >
          <mesh position={[0.11, -0.01, 0]}>
            <planeGeometry args={[0.22, 0.22]} />
            <meshBasicMaterial
              map={wingTex}
              transparent
              opacity={0.82}
              blending={THREE.AdditiveBlending}
              depthWrite={false}
              side={THREE.DoubleSide}
              toneMapped={false}
            />
          </mesh>
        </group>

        <group
          ref={fairyLeftLowerWingRef}
          position={[-0.022, -0.02, -0.025]}
          rotation={[-0.1, Math.PI - 0.32, 0.28]}
        >
          <mesh position={[0.11, -0.01, 0]}>
            <planeGeometry args={[0.22, 0.22]} />
            <meshBasicMaterial
              map={wingTex}
              transparent
              opacity={0.82}
              blending={THREE.AdditiveBlending}
              depthWrite={false}
              side={THREE.DoubleSide}
              toneMapped={false}
            />
          </mesh>
        </group>

        {/* Golden Wand & Bright Star Tip */}
        <group position={[0.1, 0.03, 0.04]} rotation={[0, 0, -0.58]}>
          <mesh position={[0, 0.11, 0]}>
            <cylinderGeometry args={[0.007, 0.01, 0.24, 8]} />
            <meshBasicMaterial color="#F3CA8A" toneMapped={false} />
          </mesh>
          <sprite ref={fairyWandStarRef} position={[0, 0.24, 0]} scale={[0.32, 0.32, 1]}>
            <spriteMaterial
              map={sparkleTex}
              color="#FFFDF5"
              transparent
              opacity={0.98}
              blending={THREE.AdditiveBlending}
              depthWrite={false}
              toneMapped={false}
            />
          </sprite>
        </group>
      </group>

      {/* Moving Fairy PointLight */}
      <pointLight
        ref={fairyLightRef}
        position={[0, 0.5, 1.0]}
        color="#FFD296"
        intensity={0}
        distance={4.5}
      />

      {/* Stardust Trail & Ambient Golden Motes */}
      <points ref={stardustRef}>
        <bufferGeometry>
          <bufferAttribute
            attach="attributes-position"
            args={[stardustMeta.positions, 3]}
          />
        </bufferGeometry>
        <pointsMaterial
          map={sparkleTex}
          size={0.16}
          color="#FFE3B3"
          transparent
          opacity={0.88}
          blending={THREE.AdditiveBlending}
          depthWrite={false}
          sizeAttenuation
          toneMapped={false}
        />
      </points>
    </group>
  );
}

export default function Hero3DCanvas(props: Hero3DCanvasProps) {
  return (
    <Canvas
      dpr={[1, 2]}
      camera={{ position: [0, 0.06, 6.4], fov: 38 }}
      gl={{ antialias: true, alpha: true, powerPreference: 'high-performance' }}
      className="h-full w-full touch-pan-y"
    >
      <ambientLight intensity={1.15} />
      <directionalLight position={[3, 4, 4]} intensity={1.25} color="#FFF7EC" />
      <directionalLight position={[-3, 2, -2]} intensity={0.45} color="#EAD8C5" />
      <Suspense fallback={null}>
        <HeroStageScene {...props} />
      </Suspense>
    </Canvas>
  );
}
