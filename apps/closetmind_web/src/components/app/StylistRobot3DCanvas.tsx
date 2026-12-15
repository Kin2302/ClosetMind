import { useRef } from 'react';
import * as THREE from 'three';
import { Canvas, useFrame } from '@react-three/fiber';
import { ContactShadows, RoundedBox } from '@react-three/drei';
import { StylistRobot3DMesh } from './StylistRobot3DMesh';

const OAK_OUTER = '#C99D6B';
const OAK_TRIM = '#B88B59';
const OAK_INTERIOR = '#7F5D3D';
const BRASS = '#D4A857';

const HANGING_GARMENTS = [
  { x: -0.17, color: '#4D739C', height: 0.54, width: 0.14 }, // Denim blazer
  { x: -0.05, color: '#E5A2A8', height: 0.62, width: 0.13 }, // Blush dress
  { x: 0.07, color: '#8AB293', height: 0.5, width: 0.14 },   // Sage knit
  { x: 0.18, color: '#F5F2EC', height: 0.52, width: 0.13 },  // Crisp white shirt
] as const;

const FLOATING_MOTES = Array.from({ length: 8 }, (_, i) => ({
  x: -1.4 + i * 0.4,
  y: 0.25 + (i % 3) * 0.38,
  z: 0.35 - (i % 2) * 0.25,
  speed: 1.4 + (i % 4) * 0.3,
  mint: i % 2 === 0,
}));

function WardrobeProp3D() {
  const rightDoorRef = useRef<THREE.Group>(null);
  const railGroupRef = useRef<THREE.Group>(null);

  useFrame((state) => {
    const t = state.clock.elapsedTime;
    // Right door swings gently open & ajar (hinged at outer right edge)
    const openFrac = 0.58 + 0.32 * Math.sin(t * 0.95);
    if (rightDoorRef.current) {
      rightDoorRef.current.rotation.y = openFrac * 1.35;
    }
    if (railGroupRef.current) {
      railGroupRef.current.rotation.z = Math.sin(t * 1.4) * 0.018;
    }
  });

  return (
    <group position={[0.78, 0.08, -0.1]} rotation={[0, -0.16, 0]}>
      {/* Main Cabinet Back & Sides */}
      <mesh position={[0, 0, -0.22]}>
        <boxGeometry args={[1.08, 1.44, 0.05]} />
        <meshStandardMaterial color={OAK_INTERIOR} roughness={0.82} />
      </mesh>
      <mesh position={[-0.515, 0, 0]}>
        <boxGeometry args={[0.05, 1.44, 0.48]} />
        <meshStandardMaterial color={OAK_OUTER} roughness={0.72} />
      </mesh>
      <mesh position={[0.515, 0, 0]}>
        <boxGeometry args={[0.05, 1.44, 0.48]} />
        <meshStandardMaterial color={OAK_OUTER} roughness={0.72} />
      </mesh>
      {/* Top Crown & Bottom Base */}
      <RoundedBox args={[1.18, 0.08, 0.56]} radius={0.015} smoothness={2} position={[0, 0.75, 0.01]}>
        <meshStandardMaterial color={OAK_TRIM} roughness={0.7} />
      </RoundedBox>
      <RoundedBox args={[1.12, 0.07, 0.52]} radius={0.015} smoothness={2} position={[0, -0.73, 0]}>
        <meshStandardMaterial color={OAK_TRIM} roughness={0.72} />
      </RoundedBox>

      {/* 4 Wooden Legs */}
      {[
        [-0.46, -0.82, 0.19],
        [0.46, -0.82, 0.19],
        [-0.46, -0.82, -0.19],
        [0.46, -0.82, -0.19],
      ].map(([lx, ly, lz], idx) => (
        <mesh key={idx} position={[lx, ly, lz]}>
          <boxGeometry args={[0.07, 0.12, 0.07]} />
          <meshStandardMaterial color={OAK_TRIM} roughness={0.75} />
        </mesh>
      ))}

      {/* Inner Top Shelf & Warm Cabinet Light */}
      <mesh position={[0, 0.44, -0.02]}>
        <boxGeometry args={[0.98, 0.035, 0.42]} />
        <meshStandardMaterial color={OAK_OUTER} roughness={0.75} />
      </mesh>
      <pointLight position={[0.2, 0.36, 0.05]} color="#FFE3B3" intensity={1.15} distance={2.2} decay={2} />

      {/* Brass Hanging Rod + Colorful Outfits Inside */}
      <mesh position={[0, 0.35, -0.02]} rotation={[0, 0, Math.PI / 2]}>
        <cylinderGeometry args={[0.014, 0.014, 0.96, 12]} />
        <meshStandardMaterial color={BRASS} metalness={0.84} roughness={0.26} />
      </mesh>
      <group ref={railGroupRef} position={[0.16, 0.35, -0.02]}>
        {HANGING_GARMENTS.map((g, idx) => (
          <group key={idx} position={[g.x, -g.height * 0.5 - 0.04, 0]}>
            <mesh position={[0, g.height * 0.5 + 0.02, 0]}>
              <boxGeometry args={[0.07, 0.03, 0.02]} />
              <meshStandardMaterial color={OAK_OUTER} roughness={0.7} />
            </mesh>
            <RoundedBox args={[g.width, g.height, 0.06]} radius={0.018} smoothness={2}>
              <meshStandardMaterial color={g.color} roughness={0.8} />
            </RoundedBox>
          </group>
        ))}
      </group>

      {/* Left Door (closed, slightly recessed inset panel + brass knob) */}
      <group position={[-0.25, 0, 0.23]}>
        <RoundedBox args={[0.48, 1.38, 0.036]} radius={0.012} smoothness={2}>
          <meshStandardMaterial color={OAK_OUTER} roughness={0.7} />
        </RoundedBox>
        <mesh position={[0.19, 0, 0.03]}>
          <sphereGeometry args={[0.024, 12, 12]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
      </group>

      {/* Right Door (hinged at outer right edge x = +0.50, swings open & ajar) */}
      <group ref={rightDoorRef} position={[0.5, 0, 0.23]}>
        <group position={[-0.24, 0, 0]}>
          <RoundedBox args={[0.48, 1.38, 0.036]} radius={0.012} smoothness={2}>
            <meshStandardMaterial color={OAK_OUTER} roughness={0.7} />
          </RoundedBox>
          <mesh position={[-0.19, 0, 0.03]}>
            <sphereGeometry args={[0.024, 12, 12]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
          </mesh>
        </group>
      </group>
    </group>
  );
}

function StageSparkles() {
  const moteRefs = useRef<(THREE.Mesh | null)[]>([]);

  useFrame((state) => {
    const t = state.clock.elapsedTime;
    for (let i = 0; i < FLOATING_MOTES.length; i++) {
      const m = moteRefs.current[i];
      if (!m) continue;
      const spec = FLOATING_MOTES[i];
      m.position.y = spec.y + Math.sin(t * spec.speed + i) * 0.08;
      const s = 0.65 + 0.45 * Math.sin(t * 2.2 + i * 1.1);
      m.scale.setScalar(s);
    }
  });

  return (
    <>
      {FLOATING_MOTES.map((spec, idx) => (
        <mesh
          key={idx}
          ref={(el) => {
            moteRefs.current[idx] = el;
          }}
          position={[spec.x, spec.y, spec.z]}
        >
          <sphereGeometry args={[0.022, 10, 10]} />
          <meshStandardMaterial
            color={spec.mint ? '#9CD1BF' : '#F4C675'}
            emissive={spec.mint ? '#7DBAA6' : '#E8B054'}
            emissiveIntensity={0.85}
          />
        </mesh>
      ))}
    </>
  );
}

export default function StylistRobot3DCanvas({
  compact = false,
}: {
  compact?: boolean;
}) {
  return (
    <Canvas
      dpr={[1, 2]}
      gl={{ antialias: true, alpha: true, powerPreference: 'high-performance' }}
      camera={{
        position: [0, 0.45, compact ? 4.45 : 4.2],
        fov: 32,
      }}
      style={{ width: '100%', height: '100%', display: 'block' }}
    >
      <ambientLight color="#FAF4EA" intensity={1.15} />
      <directionalLight position={[-2.8, 3.2, 3.8]} color="#FFF9EE" intensity={1.85} />
      <directionalLight position={[2.6, 1.4, 2.5]} color="#F2DFC4" intensity={0.75} />

      <StylistRobot3DMesh
        position={[-0.64, -0.14, 0.08]}
        rotationY={0.22}
        scale={0.94}
      />
      <WardrobeProp3D />
      <StageSparkles />

      <ContactShadows
        position={[0, -0.78, 0]}
        opacity={0.3}
        scale={4.8}
        blur={2.3}
        far={1.8}
        color="#4B3B2C"
      />
    </Canvas>
  );
}
