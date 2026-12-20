import { FirebaseError } from 'firebase/app';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
  type Unsubscribe,
} from 'firebase/firestore';
import type { AppUser } from '../auth/AuthContext';
import type { GarmentItem } from './sampleGarments';
import { firestoreDb } from '../lib/firebase';
import {
  cleanHttpsUrl,
  commentFromMap,
  defaultFramePosition,
  fittingRoomFromMap,
  garmentToRoomSnapshot,
  generateRoomCode,
  lookFromMap,
  MAX_COMMENT_LENGTH,
  MAX_LOOKS,
  MAX_LOOK_ITEMS,
  MAX_SCRATCHPAD_ITEMS,
  MAX_TRY_ON_CACHE,
  memberFromMap,
  safeRoomDisplayName,
  snapshotFromMap,
  toBoardItemMap,
  toFittingRoomMap,
  toLookMap,
  toMemberMap,
  toRackItemMap,
  toTryOnResultMap,
  toVoteMap,
  voteFromMap,
  withDefaultFrameSlot,
  type FittingRoom,
  type RoomComment,
  type RoomGarmentSnapshot,
  type RoomMember,
  type RoomOutfitLook,
  type RoomTryOnResult,
  type RoomVote,
} from './fittingRoomModels';

export class FittingRoomError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'FittingRoomError';
  }
}

function db() {
  if (!firestoreDb) {
    throw new FittingRoomError('Firebase Firestore chưa được cấu hình.');
  }
  return firestoreDb;
}

function roomsCol() {
  return collection(db(), 'fittingRooms');
}

function roomDoc(roomCode: string) {
  return doc(roomsCol(), roomCode);
}

function membersCol(roomCode: string) {
  return collection(roomDoc(roomCode), 'members');
}

function rackCol(roomCode: string) {
  return collection(roomDoc(roomCode), 'rackItems');
}

function looksCol(roomCode: string) {
  return collection(roomDoc(roomCode), 'looks');
}

function votesCol(roomCode: string) {
  return collection(roomDoc(roomCode), 'votes');
}

function commentsCol(roomCode: string) {
  return collection(roomDoc(roomCode), 'comments');
}

function userDisplayName(user: AppUser): string {
  const raw = user.displayName?.trim();
  if (raw) return safeRoomDisplayName(raw);
  const local = user.email.split('@')[0]?.trim();
  return safeRoomDisplayName(local, 'Thành viên');
}

async function enrichHostedOpenRooms(
  docs: readonly { id: string; data: () => Record<string, unknown> }[],
): Promise<FittingRoom[]> {
  const openRooms = docs
    .map((d) => fittingRoomFromMap(d.id, d.data()))
    .filter((r) => r.status === 'open')
    .sort((a, b) => b.updatedAt.getTime() - a.updatedAt.getTime());

  return Promise.all(
    openRooms.map(async (room) => {
      try {
        const looksSnap = await getDocs(looksCol(room.roomCode));
        const lookItemsCount = looksSnap.docs.reduce((acc, d) => {
          const items = d.data().items;
          return acc + (Array.isArray(items) ? items.length : 0);
        }, 0);
        return {
          ...room,
          activeLookCount: looksSnap.docs.length,
          totalGarmentCount: lookItemsCount + room.boardItems.length,
        };
      } catch {
        return room;
      }
    }),
  );
}

export async function loadHostedOpenRooms(uid: string): Promise<FittingRoom[]> {
  const q = query(roomsCol(), where('hostUid', '==', uid));
  const snap = await getDocs(q);
  return enrichHostedOpenRooms(
    snap.docs.map((d) => ({ id: d.id, data: () => d.data() as Record<string, unknown> })),
  );
}

export function watchHostedOpenRooms(
  uid: string,
  onData: (rooms: FittingRoom[]) => void,
  onError?: (err: Error) => void,
): Unsubscribe {
  let seq = 0;
  const q = query(roomsCol(), where('hostUid', '==', uid));
  return onSnapshot(
    q,
    (snap) => {
      const currentSeq = ++seq;
      void enrichHostedOpenRooms(
        snap.docs.map((d) => ({ id: d.id, data: () => d.data() as Record<string, unknown> })),
      )
        .then((rooms) => {
          if (currentSeq === seq) {
            onData(rooms);
          }
        })
        .catch((err) => {
          if (currentSeq === seq) {
            onError?.(err instanceof Error ? err : new Error('Không thể tải danh sách phòng.'));
          }
        });
    },
    (err) => {
      onError?.(err);
    },
  );
}

export async function createRoom(params: {
  host: AppUser;
  title: string;
  allowGuestContribute: boolean;
}): Promise<FittingRoom> {
  const { host, title, allowGuestContribute } = params;
  const now = new Date();
  const hostName = userDisplayName(host);
  const safeTitle = (title.trim() || 'Phối đồ cuối tuần').slice(0, 80);

  for (let attempt = 0; attempt < 6; attempt++) {
    const code = generateRoomCode();
    const room: FittingRoom = {
      roomCode: code,
      hostUid: host.uid,
      hostName,
      title: safeTitle,
      allowGuestContribute,
      status: 'open',
      boardItems: [],
      tryOnPreview: null,
      tryOnCache: [],
      createdAt: now,
      updatedAt: now,
    };

    const member: RoomMember = {
      uid: host.uid,
      displayName: hostName,
      photoUrl: host.photoUrl,
      role: 'host',
      joinedAt: now,
      lastActiveAt: now,
    };

    const initialLook: RoomOutfitLook = {
      id: 'look_1',
      title: 'Bộ #1',
      authorUid: host.uid,
      authorName: hostName,
      items: [],
      tryOnPreview: null,
      frameX: 120,
      frameY: 110,
      createdAt: now,
      updatedAt: now,
    };

    const batch = writeBatch(db());
    batch.set(roomDoc(code), toFittingRoomMap(room));
    batch.set(doc(membersCol(code), host.uid), toMemberMap(member));
    batch.set(doc(looksCol(code), initialLook.id), toLookMap(initialLook));

    try {
      await batch.commit();
      return room;
    } catch (err) {
      if (
        err instanceof FirebaseError &&
        (err.code === 'permission-denied' || err.code === 'already-exists')
      ) {
        continue;
      }
      throw err;
    }
  }

  throw new FittingRoomError('Không thể tạo mã phòng lúc này. Vui lòng thử lại.');
}

export async function createRoomWithOutfits(params: {
  host: AppUser;
  title: string;
  outfits: readonly { title: string; garments: readonly GarmentItem[] }[];
  allowGuestContribute?: boolean;
}): Promise<FittingRoom> {
  const { host, title, outfits } = params;
  const validOutfits = outfits.filter((o) => o.garments.length > 0).slice(0, MAX_LOOKS);
  const room = await createRoom({
    host,
    title,
    allowGuestContribute: params.allowGuestContribute ?? true,
  });

  if (validOutfits.length === 0) return room;

  const now = new Date();
  const hostName = userDisplayName(host);

  const uniqueGarments = new Map<string, RoomGarmentSnapshot>();
  for (const outfit of validOutfits) {
    for (const g of outfit.garments.slice(0, MAX_LOOK_ITEMS)) {
      if (!uniqueGarments.has(g.id)) {
        uniqueGarments.set(g.id, garmentToRoomSnapshot(g, host.uid, hostName));
      }
    }
  }

  if (uniqueGarments.size > 0) {
    const rackBatch = writeBatch(db());
    for (const snap of uniqueGarments.values()) {
      rackBatch.set(doc(rackCol(room.roomCode), snap.entryId), toRackItemMap(snap));
    }
    await rackBatch.commit();
  }

  for (let i = 0; i < validOutfits.length; i++) {
    const outfit = validOutfits[i];
    const safeLookTitle = (outfit.title.trim() || `Bộ #${i + 1}`).slice(0, 40);
    const positionedItems: RoomGarmentSnapshot[] = [];
    for (const g of outfit.garments.slice(0, MAX_LOOK_ITEMS)) {
      positionedItems.push(
        withDefaultFrameSlot(garmentToRoomSnapshot(g, host.uid, hostName), positionedItems),
      );
    }
    const frameOrigin = defaultFramePosition(i);

    if (i === 0) {
      await updateDoc(doc(looksCol(room.roomCode), 'look_1'), {
        title: safeLookTitle,
        frameX: frameOrigin.x,
        frameY: frameOrigin.y,
        items: positionedItems.map(toBoardItemMap),
        updatedAt: Timestamp.fromDate(now),
      });
      continue;
    }

    const lookId = `look_${i + 1}`;
    const emptyLook: RoomOutfitLook = {
      id: lookId,
      title: safeLookTitle,
      authorUid: host.uid,
      authorName: hostName,
      items: [],
      tryOnPreview: null,
      frameX: frameOrigin.x,
      frameY: frameOrigin.y,
      createdAt: now,
      updatedAt: now,
    };
    await setDoc(doc(looksCol(room.roomCode), lookId), toLookMap(emptyLook));
    if (positionedItems.length > 0) {
      await updateDoc(doc(looksCol(room.roomCode), lookId), {
        items: positionedItems.map(toBoardItemMap),
        updatedAt: Timestamp.fromDate(now),
      });
    }
  }

  return room;
}

export async function joinRoom(params: {
  roomCode: string;
  user: AppUser;
}): Promise<FittingRoom> {
  const code = params.roomCode.trim().toUpperCase();
  const { user } = params;
  const now = new Date();
  const name = userDisplayName(user);
  const memberRef = doc(membersCol(code), user.uid);

  let existingRoomSnap = null;
  try {
    existingRoomSnap = await getDoc(roomDoc(code));
  } catch (err) {
    if (!(err instanceof FirebaseError) || err.code !== 'permission-denied') {
      throw err;
    }
    existingRoomSnap = null;
  }

  if (existingRoomSnap) {
    if (!existingRoomSnap.exists() || !existingRoomSnap.data()) {
      throw new FittingRoomError(
        'Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.',
      );
    }
    const room = fittingRoomFromMap(
      existingRoomSnap.id,
      existingRoomSnap.data() as Record<string, unknown>,
    );
    if (room.status !== 'open') {
      throw new FittingRoomError('Phòng thay đồ này đã được chủ phòng đóng.');
    }

    const existingMember = await getDoc(memberRef);
    const role = room.hostUid === user.uid ? 'host' : 'guest';
    if (existingMember.exists()) {
      await updateDoc(memberRef, {
        displayName: name,
        photoUrl: cleanHttpsUrl(user.photoUrl),
        lastActiveAt: Timestamp.fromDate(now),
      });
    } else {
      await setDoc(
        memberRef,
        toMemberMap({
          uid: user.uid,
          displayName: name,
          photoUrl: user.photoUrl,
          role,
          joinedAt: now,
          lastActiveAt: now,
        }),
      );
    }
    return room;
  }

  // Join-first cho khách mới: firestore.rules kiểm tra roomOpenAfter(roomCode)
  // khi tạo members/{uid} mà không lộ nội dung phòng trước khi tham gia.
  try {
    await setDoc(
      memberRef,
      toMemberMap({
        uid: user.uid,
        displayName: name,
        photoUrl: user.photoUrl,
        role: 'guest',
        joinedAt: now,
        lastActiveAt: now,
      }),
    );
  } catch (err) {
    if (err instanceof FirebaseError && err.code === 'permission-denied') {
      throw new FittingRoomError(
        'Không tìm thấy phòng hoặc phòng đã đóng. Hãy kiểm tra lại mã 6 ký tự.',
      );
    }
    throw err;
  }

  const joinedSnap = await getDoc(roomDoc(code));
  if (!joinedSnap.exists() || !joinedSnap.data()) {
    throw new FittingRoomError(
      'Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.',
    );
  }
  return fittingRoomFromMap(
    joinedSnap.id,
    joinedSnap.data() as Record<string, unknown>,
  );
}

export async function leaveRoom(roomCode: string, uid: string): Promise<void> {
  const snap = await getDoc(roomDoc(roomCode));
  if (!snap.exists() || !snap.data()) return;
  const hostUid = typeof snap.data().hostUid === 'string' ? snap.data().hostUid : '';
  if (hostUid !== uid) {
    await deleteDoc(doc(membersCol(roomCode), uid));
  }
}

export function watchRoom(
  roomCode: string,
  onData: (room: FittingRoom | null) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    roomDoc(roomCode),
    (snap) => {
      if (!snap.exists() || !snap.data()) {
        onData(null);
        return;
      }
      onData(fittingRoomFromMap(snap.id, snap.data() as Record<string, unknown>));
    },
    onError,
  );
}

export function watchMembers(
  roomCode: string,
  onData: (members: RoomMember[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    query(membersCol(roomCode), orderBy('joinedAt')),
    (snap) => {
      onData(
        snap.docs.map((d) => memberFromMap(d.id, d.data() as Record<string, unknown>)),
      );
    },
    onError,
  );
}

export function watchRackItems(
  roomCode: string,
  onData: (items: RoomGarmentSnapshot[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    query(rackCol(roomCode), orderBy('addedAt', 'desc')),
    (snap) => {
      onData(
        snap.docs.map((d) => snapshotFromMap(d.data() as Record<string, unknown>, d.id)),
      );
    },
    onError,
  );
}

export function watchLooks(
  roomCode: string,
  onData: (looks: RoomOutfitLook[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    query(looksCol(roomCode), orderBy('createdAt')),
    (snap) => {
      onData(
        snap.docs.map((d) => lookFromMap(d.id, d.data() as Record<string, unknown>)),
      );
    },
    onError,
  );
}

export function watchVotes(
  roomCode: string,
  onData: (votes: RoomVote[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    votesCol(roomCode),
    (snap) => {
      onData(
        snap.docs.map((d) => voteFromMap(d.id, d.data() as Record<string, unknown>)),
      );
    },
    onError,
  );
}

export function watchComments(
  roomCode: string,
  onData: (comments: RoomComment[]) => void,
  onError: (err: Error) => void,
): Unsubscribe {
  return onSnapshot(
    query(commentsCol(roomCode), orderBy('createdAt', 'desc'), limit(40)),
    (snap) => {
      onData(
        snap.docs.map((d) => commentFromMap(d.id, d.data() as Record<string, unknown>)),
      );
    },
    onError,
  );
}

export async function createLook(params: {
  roomCode: string;
  lookId: string;
  title: string;
  authorUid: string;
  authorName: string;
  frameX: number;
  frameY: number;
}): Promise<RoomOutfitLook> {
  const now = new Date();
  const look: RoomOutfitLook = {
    id: params.lookId,
    title: (params.title.trim() || 'Bộ phối mới').slice(0, 40),
    authorUid: params.authorUid,
    authorName: safeRoomDisplayName(params.authorName),
    items: [],
    tryOnPreview: null,
    frameX: params.frameX,
    frameY: params.frameY,
    createdAt: now,
    updatedAt: now,
  };
  await setDoc(doc(looksCol(params.roomCode), look.id), toLookMap(look));
  return look;
}

export async function updateLookPosition(params: {
  roomCode: string;
  lookId: string;
  frameX: number;
  frameY: number;
}): Promise<void> {
  await updateDoc(doc(looksCol(params.roomCode), params.lookId), {
    frameX: params.frameX,
    frameY: params.frameY,
    updatedAt: Timestamp.now(),
  });
}

export async function putItemOnLook(params: {
  roomCode: string;
  lookId: string;
  item: RoomGarmentSnapshot;
  nextItems: RoomGarmentSnapshot[];
  saveToRack: boolean;
}): Promise<void> {
  const batch = writeBatch(db());
  if (params.saveToRack) {
    batch.set(doc(rackCol(params.roomCode), params.item.entryId), toRackItemMap(params.item));
  }
  batch.update(doc(looksCol(params.roomCode), params.lookId), {
    items: params.nextItems.slice(0, MAX_LOOK_ITEMS).map(toBoardItemMap),
    updatedAt: Timestamp.now(),
  });
  await batch.commit();
}

export async function updateLookItems(params: {
  roomCode: string;
  lookId: string;
  items: RoomGarmentSnapshot[];
}): Promise<void> {
  await updateDoc(doc(looksCol(params.roomCode), params.lookId), {
    items: params.items.slice(0, MAX_LOOK_ITEMS).map(toBoardItemMap),
    updatedAt: Timestamp.now(),
  });
}

export async function deleteLook(roomCode: string, lookId: string): Promise<void> {
  await deleteDoc(doc(looksCol(roomCode), lookId));
}

export async function putItemOnBoard(params: {
  roomCode: string;
  item: RoomGarmentSnapshot;
  nextBoardItems: RoomGarmentSnapshot[];
  saveToRack: boolean;
}): Promise<void> {
  const batch = writeBatch(db());
  if (params.saveToRack) {
    batch.set(doc(rackCol(params.roomCode), params.item.entryId), toRackItemMap(params.item));
  }
  batch.update(roomDoc(params.roomCode), {
    boardItems: params.nextBoardItems.slice(0, MAX_SCRATCHPAD_ITEMS).map(toBoardItemMap),
    updatedAt: Timestamp.now(),
  });
  await batch.commit();
}

export async function updateBoardItems(params: {
  roomCode: string;
  boardItems: RoomGarmentSnapshot[];
}): Promise<void> {
  await updateDoc(roomDoc(params.roomCode), {
    boardItems: params.boardItems.slice(0, MAX_SCRATCHPAD_ITEMS).map(toBoardItemMap),
    updatedAt: Timestamp.now(),
  });
}

export async function transferItemAcrossContainers(params: {
  roomCode: string;
  sourceLookId?: string | null;
  nextSourceLookItems?: RoomGarmentSnapshot[];
  targetLookId?: string | null;
  nextTargetLookItems?: RoomGarmentSnapshot[];
  nextBoardItems?: RoomGarmentSnapshot[];
  rackItemToSave?: RoomGarmentSnapshot;
}): Promise<void> {
  const batch = writeBatch(db());
  const now = Timestamp.now();

  if (params.rackItemToSave) {
    batch.set(
      doc(rackCol(params.roomCode), params.rackItemToSave.entryId),
      toRackItemMap(params.rackItemToSave),
    );
  }
  if (params.sourceLookId && params.nextSourceLookItems) {
    batch.update(doc(looksCol(params.roomCode), params.sourceLookId), {
      items: params.nextSourceLookItems.slice(0, MAX_LOOK_ITEMS).map(toBoardItemMap),
      updatedAt: now,
    });
  }
  if (params.targetLookId && params.nextTargetLookItems) {
    batch.update(doc(looksCol(params.roomCode), params.targetLookId), {
      items: params.nextTargetLookItems.slice(0, MAX_LOOK_ITEMS).map(toBoardItemMap),
      updatedAt: now,
    });
  }
  if (params.nextBoardItems) {
    batch.update(roomDoc(params.roomCode), {
      boardItems: params.nextBoardItems.slice(0, MAX_SCRATCHPAD_ITEMS).map(toBoardItemMap),
      updatedAt: now,
    });
  }

  await batch.commit();
}

export async function setVote(params: {
  roomCode: string;
  lookId: string;
  uid: string;
  vote: RoomVote | null;
}): Promise<void> {
  const ref = doc(votesCol(params.roomCode), `${params.lookId}_${params.uid}`);
  if (!params.vote) {
    await deleteDoc(ref);
    return;
  }
  await setDoc(ref, toVoteMap(params.vote));
}

export async function addComment(params: {
  roomCode: string;
  authorUid: string;
  authorName: string;
  text: string;
  lookId?: string | null;
}): Promise<void> {
  const cleanText = params.text.trim().slice(0, MAX_COMMENT_LENGTH);
  if (!cleanText) return;
  const payload: Record<string, unknown> = {
    authorUid: params.authorUid,
    authorName: safeRoomDisplayName(params.authorName),
    text: cleanText,
    createdAt: serverTimestamp(),
  };
  const cleanLookId = params.lookId?.trim();
  if (cleanLookId) {
    payload.lookId = cleanLookId.slice(0, 60);
  }
  await addDoc(commentsCol(params.roomCode), payload);
}

export async function updateRoomSettings(params: {
  roomCode: string;
  allowGuestContribute?: boolean;
  status?: 'open' | 'closed';
}): Promise<void> {
  const updates: Record<string, unknown> = {
    updatedAt: Timestamp.now(),
  };
  if (typeof params.allowGuestContribute === 'boolean') {
    updates.allowGuestContribute = params.allowGuestContribute;
  }
  if (params.status) {
    updates.status = params.status;
  }
  await updateDoc(roomDoc(params.roomCode), updates);
}

export async function publishLookTryOnResult(params: {
  roomCode: string;
  lookId: string;
  preview: RoomTryOnResult | null;
  cache: RoomTryOnResult[];
  updateLookPreview?: boolean;
  updateRoomPreview?: boolean;
}): Promise<void> {
  const batch = writeBatch(db());
  const now = Timestamp.now();
  const shouldUpdateLook = params.updateLookPreview ?? true;
  const shouldUpdateRoomPreview = params.updateRoomPreview ?? true;

  if (shouldUpdateLook) {
    batch.update(doc(looksCol(params.roomCode), params.lookId), {
      tryOnPreview: params.preview ? toTryOnResultMap(params.preview) : null,
      updatedAt: now,
    });
  }

  const roomPatch: Record<string, unknown> = {
    tryOnCache: params.cache.slice(0, MAX_TRY_ON_CACHE).map(toTryOnResultMap),
    updatedAt: now,
  };
  if (shouldUpdateRoomPreview) {
    roomPatch.tryOnPreview = params.preview ? toTryOnResultMap(params.preview) : null;
  }
  batch.update(roomDoc(params.roomCode), roomPatch);
  await batch.commit();
}

export async function updateRoomTryOnCacheOnly(params: {
  roomCode: string;
  cache: RoomTryOnResult[];
}): Promise<void> {
  await updateDoc(roomDoc(params.roomCode), {
    tryOnCache: params.cache.slice(0, MAX_TRY_ON_CACHE).map(toTryOnResultMap),
    updatedAt: Timestamp.now(),
  });
}

export async function clearLookTryOnResult(params: {
  roomCode: string;
  lookId: string;
  clearRoomPreview?: boolean;
  nextRoomCache?: RoomTryOnResult[];
}): Promise<void> {
  const batch = writeBatch(db());
  const now = Timestamp.now();
  batch.update(doc(looksCol(params.roomCode), params.lookId), {
    tryOnPreview: null,
    updatedAt: now,
  });

  if (params.clearRoomPreview || params.nextRoomCache !== undefined) {
    const roomPatch: Record<string, unknown> = { updatedAt: now };
    if (params.clearRoomPreview) {
      roomPatch.tryOnPreview = null;
    }
    if (params.nextRoomCache !== undefined) {
      roomPatch.tryOnCache = params.nextRoomCache
        .slice(0, MAX_TRY_ON_CACHE)
        .map(toTryOnResultMap);
    }
    batch.update(roomDoc(params.roomCode), roomPatch);
  }

  await batch.commit();
}
