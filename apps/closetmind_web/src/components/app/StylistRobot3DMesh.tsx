import { useRef } from 'react';
import * as THREE from 'three';
import { useFrame } from '@react-three/fiber';
import { RoundedBox } from '@react-three/drei';

export interface StylistRobot3DMeshProps {
  position?: [number, number, number];
  rotationY?: number;
  scale?: number;
}

const CERAMIC_WHITE = '#FAF6EE';
const MINT_SAGE = '#7DBAA6';
const BRASS = '#D4A857';
const CORAL_SCARF = '#E0826C';
const VISOR_DARK = '#211B17';
const BLUSH_PINK = '#F48C82';
const GLOW_AMBER = '#FFD479';
const SHIRT_BLUE = '#8CB6DE';

export function StylistRobot3DMesh({
  position = [0, 0, 0],
  rotationY = 0,
  scale = 1,
}: StylistRobot3DMeshProps) {
  const rootRef = useRef<THREE.Group>(null);
  const headRef = useRef<THREE.Group>(null);
  const antennaRef = useRef<THREE.Group>(null);
  const leftEyeRef = useRef<THREE.Group>(null);
  const rightEyeRef = useRef<THREE.Group>(null);
  const rightArmRef = useRef<THREE.Group>(null);
  const leftArmRef = useRef<THREE.Group>(null);
  const hangerShirtRef = useRef<THREE.Group>(null);
  const pageRefs = useRef<(THREE.Group | null)[]>([]);

  useFrame((state) => {
    const t = state.clock.elapsedTime;

    if (rootRef.current) {
      rootRef.current.position.y = position[1] + Math.sin(t * 2.2) * 0.025;
      rootRef.current.rotation.z = Math.sin(t * 1.1) * 0.018;
    }

    if (headRef.current) {
      headRef.current.rotation.y = Math.sin(t * 1.15) * 0.18;
      headRef.current.rotation.z = Math.sin(t * 1.5 + 0.5) * 0.045;
    }

    if (antennaRef.current) {
      antennaRef.current.rotation.z = Math.sin(t * 3.8) * 0.08;
    }

    // Periodic friendly blink every ~3.4s
    const blinkCycle = t % 3.4;
    const blinkScaleY =
      blinkCycle > 3.22
        ? Math.max(0.14, Math.abs(Math.cos(((blinkCycle - 3.22) / 0.18) * Math.PI)))
        : 1;
    if (leftEyeRef.current) {
      leftEyeRef.current.scale.y = blinkScaleY;
    }
    if (rightEyeRef.current) {
      rightEyeRef.current.scale.y = blinkScaleY;
    }

    // Right arm (-X) lifts & tilts the pastel-blue shirt on wooden hanger
    if (rightArmRef.current) {
      rightArmRef.current.rotation.x = -0.35 + Math.sin(t * 1.9) * 0.14;
      rightArmRef.current.rotation.z = 0.28 + Math.cos(t * 1.4) * 0.06;
    }
    if (hangerShirtRef.current) {
      hangerShirtRef.current.rotation.z = Math.sin(t * 1.9 - 0.5) * 0.09;
      hangerShirtRef.current.rotation.y = Math.sin(t * 1.2) * 0.16;
    }

    // Left arm (+X) holds open lookbook
    if (leftArmRef.current) {
      leftArmRef.current.rotation.x = -0.45 + Math.sin(t * 1.6 + 1.0) * 0.05;
    }

    // 3 hinged cream pages flipping continuously from right to left
    for (let i = 0; i < 3; i++) {
      const p = pageRefs.current[i];
      if (!p) continue;
      const cycle = (t * 0.52 + i * 0.33) % 1;
      let angle = 0.18;
      if (cycle < 0.72) {
        const u = cycle / 0.72;
        const eased = u * u * (3 - 2 * u);
        angle = 0.18 + eased * (Math.PI - 0.36);
      } else {
        angle = Math.PI - 0.18;
      }
      p.rotation.z = angle;
    }
  });

  return (
    <group ref={rootRef} position={position} rotation={[0, rotationY, 0]} scale={scale}>
      {/* Head Group */}
      <group ref={headRef} position={[0, 0.56, 0]}>
        <RoundedBox args={[0.76, 0.56, 0.62]} radius={0.22} smoothness={4}>
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.22} clearcoat={0.7} />
        </RoundedBox>

        {/* Mint-sage top crown stripe */}
        <RoundedBox args={[0.36, 0.06, 0.48]} radius={0.03} smoothness={3} position={[0, 0.265, -0.02]}>
          <meshStandardMaterial color={MINT_SAGE} roughness={0.32} />
        </RoundedBox>

        {/* Dark glossy glass visor */}
        <RoundedBox args={[0.58, 0.38, 0.14]} radius={0.12} smoothness={4} position={[0, -0.01, 0.27]}>
          <meshPhysicalMaterial
            color={VISOR_DARK}
            roughness={0.08}
            metalness={0.15}
            clearcoat={1}
          />
        </RoundedBox>

        {/* Smiling warm amber arc eyes */}
        <group ref={leftEyeRef} position={[-0.12, 0.0, 0.345]}>
          <mesh>
            <torusGeometry args={[0.048, 0.014, 8, 16, Math.PI]} />
            <meshStandardMaterial color={GLOW_AMBER} emissive={GLOW_AMBER} emissiveIntensity={1.5} />
          </mesh>
        </group>
        <group ref={rightEyeRef} position={[0.12, 0.0, 0.345]}>
          <mesh>
            <torusGeometry args={[0.048, 0.014, 8, 16, Math.PI]} />
            <meshStandardMaterial color={GLOW_AMBER} emissive={GLOW_AMBER} emissiveIntensity={1.5} />
          </mesh>
        </group>

        {/* Rosy cheek blushes */}
        <mesh position={[-0.18, -0.075, 0.342]}>
          <sphereGeometry args={[0.032, 12, 12]} />
          <meshStandardMaterial color={BLUSH_PINK} emissive={BLUSH_PINK} emissiveIntensity={0.45} />
        </mesh>
        <mesh position={[0.18, -0.075, 0.342]}>
          <sphereGeometry args={[0.032, 12, 12]} />
          <meshStandardMaterial color={BLUSH_PINK} emissive={BLUSH_PINK} emissiveIntensity={0.45} />
        </mesh>

        {/* Ear pods (brass + mint) */}
        <group position={[-0.4, 0, 0]}>
          <mesh rotation={[0, 0, Math.PI / 2]}>
            <cylinderGeometry args={[0.11, 0.11, 0.07, 20]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
          </mesh>
          <mesh position={[-0.03, 0, 0]} rotation={[0, 0, Math.PI / 2]}>
            <cylinderGeometry args={[0.07, 0.07, 0.03, 18]} />
            <meshStandardMaterial color={MINT_SAGE} roughness={0.3} />
          </mesh>
        </group>
        <group position={[0.4, 0, 0]}>
          <mesh rotation={[0, 0, Math.PI / 2]}>
            <cylinderGeometry args={[0.11, 0.11, 0.07, 20]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
          </mesh>
          <mesh position={[0.03, 0, 0]} rotation={[0, 0, Math.PI / 2]}>
            <cylinderGeometry args={[0.07, 0.07, 0.03, 18]} />
            <meshStandardMaterial color={MINT_SAGE} roughness={0.3} />
          </mesh>
        </group>

        {/* Antenna */}
        <group ref={antennaRef} position={[0, 0.29, 0]}>
          <mesh position={[0, 0.08, 0]}>
            <cylinderGeometry args={[0.015, 0.022, 0.16, 12]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
          </mesh>
          <mesh position={[0, 0.17, 0]}>
            <sphereGeometry args={[0.044, 16, 16]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.2} />
          </mesh>
        </group>
      </group>

      {/* Coral-terracotta silk neck scarf */}
      <group position={[0, 0.25, 0.02]}>
        <mesh rotation={[Math.PI / 2, 0, 0]}>
          <torusGeometry args={[0.17, 0.046, 12, 24]} />
          <meshStandardMaterial color={CORAL_SCARF} roughness={0.55} />
        </mesh>
        <mesh position={[0, -0.02, 0.19]}>
          <sphereGeometry args={[0.052, 12, 12]} />
          <meshStandardMaterial color={CORAL_SCARF} roughness={0.55} />
        </mesh>
        <mesh position={[-0.055, -0.095, 0.195]} rotation={[0.15, 0, 0.35]}>
          <boxGeometry args={[0.06, 0.13, 0.022]} />
          <meshStandardMaterial color={CORAL_SCARF} roughness={0.55} />
        </mesh>
        <mesh position={[0.055, -0.095, 0.195]} rotation={[0.15, 0, -0.35]}>
          <boxGeometry args={[0.06, 0.13, 0.022]} />
          <meshStandardMaterial color={CORAL_SCARF} roughness={0.55} />
        </mesh>
      </group>

      {/* Torso */}
      <group position={[0, -0.02, 0]}>
        <RoundedBox args={[0.48, 0.44, 0.38]} radius={0.14} smoothness={4}>
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.24} clearcoat={0.65} />
        </RoundedBox>
        <RoundedBox args={[0.3, 0.22, 0.05]} radius={0.04} smoothness={3} position={[0, -0.02, 0.175]}>
          <meshStandardMaterial color={MINT_SAGE} roughness={0.35} />
        </RoundedBox>
        <mesh position={[0, -0.17, 0]}>
          <cylinderGeometry args={[0.225, 0.225, 0.045, 22]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
      </group>

      {/* Right Arm (-X): Holds Wooden Hanger + Pastel-Blue Shirt */}
      <group ref={rightArmRef} position={[-0.29, 0.1, 0.02]}>
        <mesh>
          <sphereGeometry args={[0.072, 14, 14]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
        <mesh position={[-0.08, -0.1, 0.06]} rotation={[0.3, 0, -0.45]}>
          <cylinderGeometry args={[0.052, 0.046, 0.22, 14]} />
          <meshStandardMaterial color={MINT_SAGE} roughness={0.32} />
        </mesh>
        <mesh position={[-0.16, -0.2, 0.12]}>
          <sphereGeometry args={[0.058, 14, 14]} />
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.22} />
        </mesh>

        <group ref={hangerShirtRef} position={[-0.18, -0.23, 0.18]}>
          <mesh position={[0, -0.01, 0]}>
            <torusGeometry args={[0.032, 0.008, 8, 16, Math.PI * 1.4]} />
            <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
          </mesh>
          <mesh position={[-0.1, -0.08, 0]} rotation={[0, 0, 0.42]}>
            <boxGeometry args={[0.24, 0.022, 0.024]} />
            <meshStandardMaterial color="#C89B6C" roughness={0.65} />
          </mesh>
          <mesh position={[0.1, -0.08, 0]} rotation={[0, 0, -0.42]}>
            <boxGeometry args={[0.24, 0.022, 0.024]} />
            <meshStandardMaterial color="#C89B6C" roughness={0.65} />
          </mesh>
          <RoundedBox args={[0.36, 0.4, 0.065]} radius={0.025} smoothness={3} position={[0, -0.32, 0]}>
            <meshStandardMaterial color={SHIRT_BLUE} roughness={0.78} />
          </RoundedBox>
          <RoundedBox
            args={[0.11, 0.28, 0.055]}
            radius={0.02}
            smoothness={2}
            position={[-0.22, -0.26, 0]}
            rotation={[0, 0, -0.26]}
          >
            <meshStandardMaterial color={SHIRT_BLUE} roughness={0.78} />
          </RoundedBox>
          <RoundedBox
            args={[0.11, 0.28, 0.055]}
            radius={0.02}
            smoothness={2}
            position={[0.22, -0.26, 0]}
            rotation={[0, 0, 0.26]}
          >
            <meshStandardMaterial color={SHIRT_BLUE} roughness={0.78} />
          </RoundedBox>
          <mesh position={[-0.045, -0.125, 0.038]} rotation={[0, 0, -0.4]}>
            <boxGeometry args={[0.08, 0.045, 0.015]} />
            <meshStandardMaterial color="#FAF8F4" roughness={0.65} />
          </mesh>
          <mesh position={[0.045, -0.125, 0.038]} rotation={[0, 0, 0.4]}>
            <boxGeometry args={[0.08, 0.045, 0.015]} />
            <meshStandardMaterial color="#FAF8F4" roughness={0.65} />
          </mesh>
        </group>
      </group>

      {/* Left Arm (+X): Holds Open Flipping Fashion Lookbook */}
      <group ref={leftArmRef} position={[0.29, 0.1, 0.02]}>
        <mesh>
          <sphereGeometry args={[0.072, 14, 14]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
        <mesh position={[0.08, -0.1, 0.06]} rotation={[0.3, 0, 0.45]}>
          <cylinderGeometry args={[0.052, 0.046, 0.22, 14]} />
          <meshStandardMaterial color={MINT_SAGE} roughness={0.32} />
        </mesh>
        <mesh position={[0.16, -0.2, 0.12]}>
          <sphereGeometry args={[0.058, 14, 14]} />
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.22} />
        </mesh>

        <group position={[0.14, -0.2, 0.26]} rotation={[0.38, -0.25, 0]}>
          <mesh position={[-0.14, 0, 0]} rotation={[0, 0, -0.15]}>
            <boxGeometry args={[0.28, 0.02, 0.34]} />
            <meshStandardMaterial color={CORAL_SCARF} roughness={0.6} />
          </mesh>
          <mesh position={[0.14, 0, 0]} rotation={[0, 0, 0.15]}>
            <boxGeometry args={[0.28, 0.02, 0.34]} />
            <meshStandardMaterial color={CORAL_SCARF} roughness={0.6} />
          </mesh>
          <mesh position={[-0.13, 0.018, 0]} rotation={[0, 0, -0.15]}>
            <boxGeometry args={[0.25, 0.02, 0.31]} />
            <meshStandardMaterial color="#FAF4E8" roughness={0.75} />
          </mesh>
          <mesh position={[0.13, 0.018, 0]} rotation={[0, 0, 0.15]}>
            <boxGeometry args={[0.25, 0.02, 0.31]} />
            <meshStandardMaterial color="#FAF4E8" roughness={0.75} />
          </mesh>
          {[0, 1, 2].map((idx) => (
            <group
              key={idx}
              ref={(el) => {
                pageRefs.current[idx] = el;
              }}
              position={[0, 0.032, 0]}
            >
              <mesh position={[0.115, 0, 0]}>
                <boxGeometry args={[0.23, 0.006, 0.29]} />
                <meshStandardMaterial color="#FFFDF8" roughness={0.7} />
              </mesh>
              <mesh position={[0.115, 0.005, -0.02]}>
                <boxGeometry args={[0.1, 0.004, 0.13]} />
                <meshStandardMaterial
                  color={idx === 0 ? SHIRT_BLUE : idx === 1 ? '#E69A94' : MINT_SAGE}
                  roughness={0.6}
                />
              </mesh>
            </group>
          ))}
        </group>
      </group>

      {/* Legs */}
      <group position={[-0.12, -0.25, 0]}>
        <mesh>
          <sphereGeometry args={[0.068, 12, 12]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
        <mesh position={[0, -0.11, 0]}>
          <cylinderGeometry args={[0.064, 0.056, 0.16, 14]} />
          <meshStandardMaterial color={MINT_SAGE} roughness={0.32} />
        </mesh>
        <RoundedBox args={[0.15, 0.095, 0.22]} radius={0.04} smoothness={3} position={[0, -0.23, 0.03]}>
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.24} clearcoat={0.6} />
        </RoundedBox>
      </group>
      <group position={[0.12, -0.25, 0]}>
        <mesh>
          <sphereGeometry args={[0.068, 12, 12]} />
          <meshStandardMaterial color={BRASS} metalness={0.85} roughness={0.25} />
        </mesh>
        <mesh position={[0, -0.11, 0]}>
          <cylinderGeometry args={[0.064, 0.056, 0.16, 14]} />
          <meshStandardMaterial color={MINT_SAGE} roughness={0.32} />
        </mesh>
        <RoundedBox args={[0.15, 0.095, 0.22]} radius={0.04} smoothness={3} position={[0, -0.23, 0.03]}>
          <meshPhysicalMaterial color={CERAMIC_WHITE} roughness={0.24} clearcoat={0.6} />
        </RoundedBox>
      </group>
    </group>
  );
}
