import {
  doc,
  getDoc,
  increment,
  onSnapshot,
  setDoc,
  Timestamp,
  writeBatch,
  type Unsubscribe,
} from 'firebase/firestore';
import { firestoreDb } from '../lib/firebase';
import {
  createDefaultStyleMemory,
  styleMemoryFromFirestore,
  styleMemoryToFirestore,
  weeklyPlanFromFirestore,
  weeklyPlanToFirestore,
  type StyleMemory,
  type WeeklyPlan,
} from './plannerModels';

function requireDb() {
  if (!firestoreDb) {
    throw new Error('Firebase Firestore chưa được cấu hình.');
  }
  return firestoreDb;
}

function styleMemoryDocRef(uid: string) {
  return doc(requireDb(), 'users', uid, 'preferences', 'styleMemory');
}

function weeklyPlanDocRef(uid: string) {
  return doc(requireDb(), 'users', uid, 'weeklyPlans', 'current');
}

export function watchStyleMemory(
  uid: string,
  onData: (memory: StyleMemory) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    styleMemoryDocRef(uid),
    (snap) => {
      if (!snap.exists()) {
        onData(createDefaultStyleMemory());
        return;
      }
      onData(styleMemoryFromFirestore(snap.data() as Record<string, unknown>));
    },
    (err) => {
      onError?.(err);
    },
  );
}

export async function loadStyleMemory(uid: string): Promise<StyleMemory> {
  const snap = await getDoc(styleMemoryDocRef(uid));
  if (!snap.exists()) return createDefaultStyleMemory();
  return styleMemoryFromFirestore(snap.data() as Record<string, unknown>);
}

export async function saveStyleMemory(uid: string, memory: StyleMemory): Promise<void> {
  await setDoc(styleMemoryDocRef(uid), styleMemoryToFirestore(memory));
}

export function watchWeeklyPlan(
  uid: string,
  onData: (plan: WeeklyPlan | null) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    weeklyPlanDocRef(uid),
    (snap) => {
      if (!snap.exists()) {
        onData(null);
        return;
      }
      onData(weeklyPlanFromFirestore(snap.data() as Record<string, unknown>));
    },
    (err) => {
      onError?.(err);
    },
  );
}

export async function loadWeeklyPlan(uid: string): Promise<WeeklyPlan | null> {
  const snap = await getDoc(weeklyPlanDocRef(uid));
  if (!snap.exists()) return null;
  return weeklyPlanFromFirestore(snap.data() as Record<string, unknown>);
}

export async function saveWeeklyPlan(uid: string, plan: WeeklyPlan): Promise<void> {
  await setDoc(weeklyPlanDocRef(uid), weeklyPlanToFirestore(plan));
}

export async function commitWeeklyDayWorn(
  uid: string,
  params: {
    garmentIds: readonly string[];
    memory: StyleMemory;
    plan: WeeklyPlan;
  },
): Promise<void> {
  const db = requireDb();
  const now = Timestamp.now();
  const batch = writeBatch(db);

  for (const garmentId of params.garmentIds) {
    const garmentRef = doc(db, 'users', uid, 'garments', garmentId);
    batch.update(garmentRef, {
      wearCount: increment(1),
      lastWornAt: now,
      updatedAt: now,
    });
  }

  batch.set(styleMemoryDocRef(uid), styleMemoryToFirestore(params.memory, now));
  batch.set(weeklyPlanDocRef(uid), weeklyPlanToFirestore(params.plan, now));

  await batch.commit();
}

export async function commitQuickOutfitWorn(
  uid: string,
  params: {
    garmentIds: readonly string[];
    memory: StyleMemory;
  },
): Promise<void> {
  const db = requireDb();
  const now = Timestamp.now();
  const batch = writeBatch(db);

  for (const garmentId of params.garmentIds) {
    const garmentRef = doc(db, 'users', uid, 'garments', garmentId);
    batch.update(garmentRef, {
      wearCount: increment(1),
      lastWornAt: now,
      updatedAt: now,
    });
  }

  batch.set(styleMemoryDocRef(uid), styleMemoryToFirestore(params.memory, now));
  await batch.commit();
}
