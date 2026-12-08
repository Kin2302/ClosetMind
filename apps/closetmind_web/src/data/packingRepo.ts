import {
  deleteDoc,
  doc,
  onSnapshot,
  serverTimestamp,
  setDoc,
  updateDoc,
  type Unsubscribe,
} from 'firebase/firestore';
import { firestoreDb } from '../lib/firebase';
import {
  MAX_PACKING_ITEMS,
  packingPlanFromFirestore,
  packingPlanToFirestore,
  type TravelPackingPlan,
} from './packingModels';

function requireDb() {
  if (!firestoreDb) {
    throw new Error('Firebase Firestore chưa được cấu hình.');
  }
  return firestoreDb;
}

function packingPlanDocRef(uid: string) {
  return doc(requireDb(), 'users', uid, 'packingPlans', 'current');
}

export function watchPackingPlan(
  uid: string,
  onData: (plan: TravelPackingPlan | null) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    packingPlanDocRef(uid),
    (snap) => {
      if (!snap.exists()) {
        onData(null);
        return;
      }
      onData(packingPlanFromFirestore(snap.data() as Record<string, unknown>));
    },
    (err) => {
      onError?.(err);
    },
  );
}

export async function savePackingPlan(uid: string, plan: TravelPackingPlan): Promise<void> {
  await setDoc(packingPlanDocRef(uid), packingPlanToFirestore(plan));
}

export async function updatePackingCheckedItems(
  uid: string,
  checkedItemIds: readonly string[],
): Promise<void> {
  const unique = Array.from(
    new Set(checkedItemIds.map((s) => s.trim()).filter((s) => s.length > 0)),
  ).slice(0, MAX_PACKING_ITEMS);
  await updateDoc(packingPlanDocRef(uid), {
    checkedItemIds: unique,
    updatedAt: serverTimestamp(),
  });
}

export async function deletePackingPlan(uid: string): Promise<void> {
  await deleteDoc(packingPlanDocRef(uid));
}
