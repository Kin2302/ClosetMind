import { useEffect, useRef, useState, type FormEvent } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import {
  ArrowLeft,
  Check,
  Copy,
  DoorOpen,
  Loader2,
  Lock,
  Plus,
  Settings,
  Trash2,
  UserPlus,
  Users,
} from 'lucide-react';
import { AtelierScanBeam, ShimmerCta } from '../components/motion/AtelierMotion';
import { getGreetingName, useAuth } from '../auth/AuthContext';
import {
  applyRoomLookSlotSelection,
  clampNumber,
  computeLookSignature,
  defaultFrameSlotFor,
  extractRoomCode,
  garmentToRoomSnapshot,
  isOwnedRoomTryOnPublicId,
  MAX_LOOKS,
  MAX_LOOK_ITEMS,
  MAX_SCRATCHPAD_ITEMS,
  nextFreeFramePosition,
  safeRoomDisplayName,
  withDefaultFrameSlot,
  type FittingRoom,
  type RoomComment,
  type RoomGarmentSnapshot,
  type RoomMember,
  type RoomOutfitLook,
  type RoomPreviewFixture,
  type RoomTryOnResult,
  type RoomVote,
  type RoomVoteReaction,
} from '../data/fittingRoomModels';
import {
  addComment,
  clearLookTryOnResult,
  createLook,
  createRoom,
  deleteLook,
  joinRoom,
  leaveRoom,
  loadHostedOpenRooms,
  publishLookTryOnResult,
  putItemOnBoard,
  putItemOnLook,
  setVote,
  transferItemAcrossContainers,
  updateBoardItems,
  updateLookItems,
  updateLookPosition,
  updateRoomSettings,
  updateRoomTryOnCacheOnly,
  watchComments,
  watchHostedOpenRooms,
  watchLooks,
  watchMembers,
  watchRackItems,
  watchRoom,
  watchVotes,
} from '../data/fittingRoomRepo';
import type { GarmentItem } from '../data/sampleGarments';
import { watchGarments } from '../data/wardrobeRepo';
import { deleteGarmentMedia } from '../lib/garmentMediaService';
import {
  RoomMoodboardCanvas,
  type CanvasDropPayload,
} from '../components/app/RoomMoodboardCanvas';
import {
  RoomCommentsDrawer,
  RoomGarmentPanel,
  RoomInviteDialog,
  RoomSettingsDialog,
} from '../components/app/RoomSidePanels';
import { RoomTryOnModal } from '../components/app/RoomTryOnModal';

export function FittingRoomPage({ preview }: { preview?: RoomPreviewFixture }) {
  const { user } = useAuth();
  const { roomCode: routeRoomCode } = useParams<{ roomCode?: string }>();
  const navigate = useNavigate();
  const location = useLocation();
  const isPreview = Boolean(preview);

  const effectiveUid = preview?.currentUser.uid ?? user?.uid ?? '';
  const effectiveName = preview?.currentUser.displayName ?? getGreetingName(user);

  const [ownGarments, setOwnGarments] = useState<GarmentItem[]>(
    () => preview?.ownGarments ?? [],
  );
  const [hostedRooms, setHostedRooms] = useState<FittingRoom[]>(
    () => preview?.hostedRooms ?? [],
  );
  const [loadingLobby, setLoadingLobby] = useState(false);

  const [activeRoom, setActiveRoom] = useState<FittingRoom | null>(
    () => preview?.room ?? null,
  );
  const [members, setMembers] = useState<RoomMember[]>(() => preview?.members ?? []);
  const [rackItems, setRackItems] = useState<RoomGarmentSnapshot[]>(
    () => preview?.rackItems ?? [],
  );
  const [looks, setLooks] = useState<RoomOutfitLook[]>(() => preview?.looks ?? []);
  const [votes, setVotes] = useState<RoomVote[]>(() => preview?.votes ?? []);
  const [comments, setComments] = useState<RoomComment[]>(() => preview?.comments ?? []);

  const [activeLookId, setActiveLookId] = useState<string | null>(
    () => preview?.looks[0]?.id ?? null,
  );
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirmLobbyCloseCode, setConfirmLobbyCloseCode] = useState<string | null>(null);
  const [closingLobbyCode, setClosingLobbyCode] = useState<string | null>(null);

  // Lobby form state
  const [createTitle, setCreateTitle] = useState('');
  const [allowGuestContribute, setAllowGuestContribute] = useState(true);
  const [joinInput, setJoinInput] = useState('');

  // Room panels & modals
  const [isDockOpen, setIsDockOpen] = useState(() =>
    typeof window !== 'undefined' ? window.innerWidth >= 768 : true,
  );
  const [commentsOpen, setCommentsOpen] = useState(false);
  const [commentsFocusLook, setCommentsFocusLook] = useState<RoomOutfitLook | null>(null);
  const [inviteOpen, setInviteOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [tryOnLook, setTryOnLook] = useState<RoomOutfitLook | null>(null);
  const [copiedCode, setCopiedCode] = useState(false);

  const autoJoinedCodeRef = useRef<string | null>(null);
  const closingBySelfRef = useRef<string | null>(null);
  const autoCollapsedDockRoomRef = useRef<string | null>(null);

  // Load user's own closet & hosted rooms (live mode)
  useEffect(() => {
    if (isPreview || !user) return;
    const unsubGarments = watchGarments(
      user.uid,
      (items) => setOwnGarments(items),
      () => {},
    );
    setLoadingLobby(true);
    const unsubHostedRooms = watchHostedOpenRooms(
      user.uid,
      (rooms) => {
        setHostedRooms(rooms);
        setLoadingLobby(false);
      },
      () => {
        setLoadingLobby(false);
      },
    );
    return () => {
      unsubGarments();
      unsubHostedRooms();
    };
  }, [isPreview, user?.uid]);

  useEffect(() => {
    if (!routeRoomCode) {
      autoJoinedCodeRef.current = null;
    }
  }, [routeRoomCode]);

  useEffect(() => {
    const state = location.state as { openInvite?: boolean } | null;
    if (!isPreview && activeRoom && state?.openInvite) {
      setIsDockOpen(false);
      setInviteOpen(true);
      navigate(location.pathname, { replace: true, state: null });
    }
  }, [isPreview, activeRoom, location.state, location.pathname, navigate]);

  useEffect(() => {
    if (!activeRoom) {
      autoCollapsedDockRoomRef.current = null;
      return;
    }
    if (looks.length >= 2 && autoCollapsedDockRoomRef.current !== activeRoom.roomCode) {
      autoCollapsedDockRoomRef.current = activeRoom.roomCode;
      setIsDockOpen(false);
    }
  }, [activeRoom?.roomCode, looks.length]);

  const cleanupOwnedRoomTryOnCache = (room: FittingRoom) => {
    for (const c of room.tryOnCache) {
      if (
        c.createdByUid === effectiveUid &&
        isOwnedRoomTryOnPublicId(c.resultPublicId, effectiveUid)
      ) {
        void deleteGarmentMedia(c.resultPublicId!).catch(() => {});
      }
    }
  };

  const resetActiveRoomUi = () => {
    setActiveRoom(null);
    setSettingsOpen(false);
    setInviteOpen(false);
    setCommentsOpen(false);
    setTryOnLook(null);
    setError(null);
  };

  // Auto-join if route has /app/rooms/:roomCode
  useEffect(() => {
    if (isPreview || !user || !routeRoomCode) return;
    const normalized = extractRoomCode(routeRoomCode);
    if (!normalized) {
      setError('Đường dẫn phòng không hợp lệ. Mã phòng gồm 6 ký tự.');
      return;
    }
    if (activeRoom?.roomCode === normalized) return;
    if (autoJoinedCodeRef.current === normalized) return;
    autoJoinedCodeRef.current = normalized;

    setBusy(true);
    setError(null);
    void joinRoom({ roomCode: normalized, user })
      .then((room) => {
        setActiveRoom(room);
      })
      .catch((err) => {
        setError(
          err instanceof Error ? err.message : 'Không thể vào phòng lúc này.',
        );
      })
      .finally(() => setBusy(false));
  }, [isPreview, user, routeRoomCode, activeRoom?.roomCode]);

  // Watch 6 Firestore realtime streams when inside a room (live mode)
  useEffect(() => {
    if (isPreview || !activeRoom) return;
    const code = activeRoom.roomCode;
    const onWatchErr = () => {
      setError('Kết nối phòng thay đồ đang tạm gián đoạn.');
    };

    const unsubs = [
      watchRoom(
        code,
        (next) => {
          if (!next) {
            resetActiveRoomUi();
            setNotice('Phòng thay đồ này không còn tồn tại.');
            navigate('/app/rooms', { replace: true });
            return;
          }
          if (next.status === 'closed') {
            if (closingBySelfRef.current === code) {
              closingBySelfRef.current = null;
              return;
            }
            resetActiveRoomUi();
            setNotice(`Chủ phòng đã đóng phòng #${code}.`);
            navigate('/app/rooms', { replace: true });
            if (user) {
              void loadHostedOpenRooms(user.uid)
                .then(setHostedRooms)
                .catch(() => {});
            }
            return;
          }
          setActiveRoom(next);
        },
        onWatchErr,
      ),
      watchMembers(code, setMembers, onWatchErr),
      watchRackItems(code, setRackItems, onWatchErr),
      watchLooks(
        code,
        (nextLooks) => {
          setLooks(nextLooks);
          setActiveLookId((prev) => {
            if (prev && nextLooks.some((l) => l.id === prev)) return prev;
            return nextLooks[0]?.id ?? null;
          });
        },
        onWatchErr,
      ),
      watchVotes(code, setVotes, onWatchErr),
      watchComments(code, setComments, onWatchErr),
    ];

    return () => {
      for (const unsub of unsubs) unsub();
    };
  }, [isPreview, activeRoom?.roomCode]);

  const activeLook =
    looks.find((l) => l.id === activeLookId) ?? looks[0] ?? null;

  const isHost = Boolean(activeRoom && effectiveUid && activeRoom.hostUid === effectiveUid);
  const canContributeOwn = Boolean(
    activeRoom && activeRoom.status === 'open' && (isHost || activeRoom.allowGuestContribute),
  );

  // --- Lobby Actions ---
  const handleCreateRoom = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    setNotice(null);

    if (isPreview) {
      const created = preview!.room;
      setActiveRoom({
        ...created,
        title: createTitle.trim() || created.title,
        allowGuestContribute,
      });
      setMembers(preview!.members);
      setRackItems(preview!.rackItems);
      setLooks(preview!.looks);
      setVotes(preview!.votes);
      setComments(preview!.comments);
      setActiveLookId(preview!.looks[0]?.id ?? null);
      return;
    }

    if (!user || busy) return;
    setBusy(true);
    try {
      const room = await createRoom({
        host: user,
        title: createTitle,
        allowGuestContribute,
      });
      setActiveRoom(room);
      setHostedRooms((prev) => [room, ...prev.filter((r) => r.roomCode !== room.roomCode)]);
      navigate(`/app/rooms/${room.roomCode}`, { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Không thể tạo phòng lúc này.');
    } finally {
      setBusy(false);
    }
  };

  const handleJoinByCode = async (rawInput: string) => {
    setError(null);
    setNotice(null);
    const code = extractRoomCode(rawInput);
    if (!code) {
      setError('Mã phòng cần gồm 6 ký tự (hoặc dán link mời hợp lệ).');
      return;
    }

    if (isPreview) {
      if (code === preview!.room.roomCode) {
        setActiveRoom(preview!.room);
        setMembers(preview!.members);
        setRackItems(preview!.rackItems);
        setLooks(preview!.looks);
        setVotes(preview!.votes);
        setComments(preview!.comments);
        setActiveLookId(preview!.looks[0]?.id ?? null);
      } else {
        setError('Không tìm thấy phòng với mã này. Hãy kiểm tra lại mã 6 ký tự.');
      }
      return;
    }

    if (!user || busy) return;
    setBusy(true);
    try {
      const room = await joinRoom({ roomCode: code, user });
      setActiveRoom(room);
      navigate(`/app/rooms/${room.roomCode}`, { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Không thể vào phòng lúc này.');
    } finally {
      setBusy(false);
    }
  };

  const handleLeaveRoom = async () => {
    const leaving = activeRoom;
    resetActiveRoomUi();
    setNotice(null);

    if (isPreview) return;

    navigate('/app/rooms', { replace: true });
    if (leaving && user && leaving.hostUid !== user.uid) {
      await leaveRoom(leaving.roomCode, user.uid).catch(() => {});
    }
    if (user) {
      void loadHostedOpenRooms(user.uid)
        .then(setHostedRooms)
        .catch(() => {});
    }
  };

  const handleCloseRoomFromLobby = async (room: FittingRoom) => {
    setError(null);
    if (isPreview) {
      setHostedRooms((prev) => prev.filter((r) => r.roomCode !== room.roomCode));
      setConfirmLobbyCloseCode(null);
      setNotice(`Đã đóng phòng #${room.roomCode}.`);
      return;
    }

    setClosingLobbyCode(room.roomCode);
    try {
      await updateRoomSettings({
        roomCode: room.roomCode,
        status: 'closed',
      });
      cleanupOwnedRoomTryOnCache(room);
      setHostedRooms((prev) => prev.filter((r) => r.roomCode !== room.roomCode));
      setConfirmLobbyCloseCode(null);
      setNotice(`Đã đóng phòng #${room.roomCode} và dọn ảnh thử đồ.`);
    } catch {
      setError('Không thể đóng phòng lúc này. Vui lòng thử lại.');
    } finally {
      setClosingLobbyCode(null);
    }
  };

  // --- Moodboard & Look Actions ---
  const handleCreateLook = async () => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    if (looks.length >= MAX_LOOKS) {
      setError(`Mỗi phòng tối đa ${MAX_LOOKS} bộ phối.`);
      return;
    }
    let nextNumber = looks.length + 1;
    const ids = new Set(looks.map((l) => l.id));
    while (ids.has(`look_${nextNumber}`)) nextNumber++;

    const lookId = `look_${nextNumber}`;
    const title = `Bộ #${nextNumber}`;
    const pos = nextFreeFramePosition(looks);
    const now = new Date();
    const newLook: RoomOutfitLook = {
      id: lookId,
      title,
      authorUid: effectiveUid,
      authorName: safeRoomDisplayName(effectiveName),
      items: [],
      tryOnPreview: null,
      frameX: pos.x,
      frameY: pos.y,
      createdAt: now,
      updatedAt: now,
    };

    if (isPreview) {
      setLooks((prev) => [...prev, newLook]);
      setActiveLookId(lookId);
      return;
    }

    try {
      await createLook({
        roomCode: activeRoom.roomCode,
        lookId,
        title,
        authorUid: effectiveUid,
        authorName: effectiveName,
        frameX: pos.x,
        frameY: pos.y,
      });
      setActiveLookId(lookId);
    } catch {
      setError('Không thể tạo bộ phối mới. Vui lòng thử lại.');
    }
  };

  const handleDeleteLook = async (lookId: string) => {
    if (!activeRoom || activeRoom.status !== 'open' || looks.length <= 1) return;
    if (isPreview) {
      setLooks((prev) => {
        const next = prev.filter((l) => l.id !== lookId);
        if (activeLookId === lookId) setActiveLookId(next[0]?.id ?? null);
        return next;
      });
      return;
    }
    try {
      await deleteLook(activeRoom.roomCode, lookId);
    } catch {
      setError('Không thể xóa bộ phối lúc này.');
    }
  };

  const handleMoveLookFrame = async (lookId: string, frameX: number, frameY: number) => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    const safeX = clampNumber(frameX, 24, 1660);
    const safeY = clampNumber(frameY, 40, 920);
    if (isPreview) {
      setLooks((prev) =>
        prev.map((l) => (l.id === lookId ? { ...l, frameX: safeX, frameY: safeY } : l)),
      );
      return;
    }
    try {
      await updateLookPosition({
        roomCode: activeRoom.roomCode,
        lookId,
        frameX: safeX,
        frameY: safeY,
      });
    } catch {
      setError('Không thể cập nhật vị trí khung bộ đồ.');
    }
  };

  const handleSelectRackItem = async (item: RoomGarmentSnapshot) => {
    if (!activeRoom || activeRoom.status !== 'open' || !activeLook) return;
    const nextItems = applyRoomLookSlotSelection(activeLook.items, item, MAX_LOOK_ITEMS);
    if (isPreview) {
      setLooks((prev) =>
        prev.map((l) => (l.id === activeLook.id ? { ...l, items: nextItems } : l)),
      );
      return;
    }
    try {
      await updateLookItems({
        roomCode: activeRoom.roomCode,
        lookId: activeLook.id,
        items: nextItems,
      });
    } catch (err) {
      console.error('[FittingRoom] updateLookItems error:', err);
      setError('Không thể cập nhật bộ phối.');
    }
  };

  const handleSelectOwnItem = async (item: GarmentItem) => {
    if (!activeRoom || activeRoom.status !== 'open' || !activeLook) return;
    if (!canContributeOwn) {
      setError('Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.');
      return;
    }
    const base = garmentToRoomSnapshot(item, effectiveUid, effectiveName);
    const slotted = withDefaultFrameSlot(base, activeLook.items);
    const nextItems = applyRoomLookSlotSelection(activeLook.items, slotted, MAX_LOOK_ITEMS);
    const wasRemoved =
      activeLook.items.some((e) => e.entryId === base.entryId) &&
      !nextItems.some((e) => e.entryId === base.entryId);
    const alreadyOnRack = rackItems.some((e) => e.entryId === base.entryId);

    if (isPreview) {
      if (!wasRemoved && !alreadyOnRack) {
        setRackItems((prev) => [base, ...prev]);
      }
      setLooks((prev) =>
        prev.map((l) => (l.id === activeLook.id ? { ...l, items: nextItems } : l)),
      );
      return;
    }

    try {
      await putItemOnLook({
        roomCode: activeRoom.roomCode,
        lookId: activeLook.id,
        item: base,
        nextItems,
        saveToRack: !wasRemoved && !alreadyOnRack,
      });
    } catch (err) {
      console.error('[FittingRoom] putItemOnLook error:', err);
      setError('Không thể đưa món đồ lên bộ phối.');
    }
  };

  const handleDropExternalItem = async (
    payload: CanvasDropPayload,
    targetLookId: string | null,
    x: number,
    y: number,
  ) => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    let base: RoomGarmentSnapshot | null = null;
    let saveToRack = false;

    if (payload.source === 'rack') {
      base = rackItems.find((r) => r.entryId === payload.garmentId) ?? null;
    } else {
      if (!canContributeOwn) {
        setError('Chủ phòng hiện đang tắt quyền góp món mới từ tủ riêng.');
        return;
      }
      const own = ownGarments.find((g) => g.id === payload.garmentId);
      if (own) {
        base = garmentToRoomSnapshot(own, effectiveUid, effectiveName);
        saveToRack = !rackItems.some((r) => r.entryId === base!.entryId);
      }
    }
    if (!base) return;

    if (targetLookId) {
      const targetLook = looks.find((l) => l.id === targetLookId);
      if (!targetLook) return;
      const existingIdx = targetLook.items.findIndex((i) => i.entryId === base!.entryId);
      if (existingIdx === -1 && targetLook.items.length >= MAX_LOOK_ITEMS) {
        setError(`Mỗi khung tối đa ${MAX_LOOK_ITEMS} món đồ.`);
        return;
      }
      const maxZ = targetLook.items.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
      const placed: RoomGarmentSnapshot = {
        ...base,
        posX: clampNumber(x, 0.08, 0.92),
        posY: clampNumber(y, 0.08, 0.92),
        scale: base.scale ?? 1,
        zIndex: Math.min(100, maxZ + 1),
      };
      const nextItems =
        existingIdx !== -1
          ? targetLook.items.map((i, idx) => (idx === existingIdx ? placed : i))
          : [...targetLook.items, placed];

      if (isPreview) {
        if (saveToRack) setRackItems((prev) => [base!, ...prev]);
        setLooks((prev) =>
          prev.map((l) => (l.id === targetLookId ? { ...l, items: nextItems } : l)),
        );
        setActiveLookId(targetLookId);
        return;
      }

      try {
        await putItemOnLook({
          roomCode: activeRoom.roomCode,
          lookId: targetLookId,
          item: base,
          nextItems,
          saveToRack,
        });
        setActiveLookId(targetLookId);
      } catch (err) {
        console.error('[FittingRoom] drop putItemOnLook error:', err);
        setError('Không thể thả món đồ vào khung.');
      }
      return;
    }

    // Drop on scratchpad
    const existingIdx = activeRoom.boardItems.findIndex((i) => i.entryId === base!.entryId);
    if (existingIdx === -1 && activeRoom.boardItems.length >= MAX_SCRATCHPAD_ITEMS) {
      setError(`Vùng nháp tối đa ${MAX_SCRATCHPAD_ITEMS} món đồ.`);
      return;
    }
    const maxZ = activeRoom.boardItems.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
    const placed: RoomGarmentSnapshot = {
      ...base,
      posX: clampNumber(x, 40, 1920),
      posY: clampNumber(y, 40, 1320),
      scale: base.scale ?? 1,
      zIndex: Math.min(100, maxZ + 1),
    };
    const nextBoard =
      existingIdx !== -1
        ? activeRoom.boardItems.map((i, idx) => (idx === existingIdx ? placed : i))
        : [...activeRoom.boardItems, placed];

    if (isPreview) {
      if (saveToRack) setRackItems((prev) => [base!, ...prev]);
      setActiveRoom((prev) => (prev ? { ...prev, boardItems: nextBoard } : prev));
      return;
    }

    try {
      await putItemOnBoard({
        roomCode: activeRoom.roomCode,
        item: base,
        nextBoardItems: nextBoard,
        saveToRack,
      });
    } catch {
      setError('Không thể đặt món đồ lên vùng nháp.');
    }
  };

  const handleMoveStickerAcross = async ({
    entryId,
    fromLookId,
    toLookId,
    destX,
    destY,
  }: {
    entryId: string;
    fromLookId: string | null;
    toLookId: string | null;
    destX: number;
    destY: number;
  }) => {
    if (!activeRoom || activeRoom.status !== 'open') return;

    const sourceList = fromLookId
      ? (looks.find((l) => l.id === fromLookId)?.items ?? [])
      : activeRoom.boardItems;
    const moving = sourceList.find((i) => i.entryId === entryId);
    if (!moving) return;

    if (fromLookId === toLookId) {
      if (fromLookId) {
        const nextItems = sourceList.map((i) =>
          i.entryId === entryId
            ? { ...i, posX: clampNumber(destX, 0.08, 0.92), posY: clampNumber(destY, 0.08, 0.92) }
            : i,
        );
        if (isPreview) {
          setLooks((prev) =>
            prev.map((l) => (l.id === fromLookId ? { ...l, items: nextItems } : l)),
          );
          return;
        }
        await updateLookItems({ roomCode: activeRoom.roomCode, lookId: fromLookId, items: nextItems });
      } else {
        const nextBoard = sourceList.map((i) =>
          i.entryId === entryId
            ? { ...i, posX: clampNumber(destX, 40, 1920), posY: clampNumber(destY, 40, 1320) }
            : i,
        );
        if (isPreview) {
          setActiveRoom((prev) => (prev ? { ...prev, boardItems: nextBoard } : prev));
          return;
        }
        await updateBoardItems({ roomCode: activeRoom.roomCode, boardItems: nextBoard });
      }
      return;
    }

    const nextSource = sourceList.filter((i) => i.entryId !== entryId);
    if (toLookId) {
      const targetLook = looks.find((l) => l.id === toLookId);
      if (!targetLook) return;
      const alreadyIn = targetLook.items.some((i) => i.entryId === entryId);
      if (!alreadyIn && targetLook.items.length >= MAX_LOOK_ITEMS) {
        setError(`Mỗi khung tối đa ${MAX_LOOK_ITEMS} món đồ.`);
        return;
      }
      const maxZ = targetLook.items.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
      const placed: RoomGarmentSnapshot = {
        ...moving,
        posX: clampNumber(destX, 0.08, 0.92),
        posY: clampNumber(destY, 0.08, 0.92),
        scale: moving.scale ?? 1,
        zIndex: Math.min(100, maxZ + 1),
      };
      const nextTarget = alreadyIn
        ? targetLook.items.map((i) => (i.entryId === entryId ? placed : i))
        : [...targetLook.items, placed];

      if (isPreview) {
        setLooks((prev) =>
          prev.map((l) => {
            if (l.id === fromLookId) return { ...l, items: nextSource };
            if (l.id === toLookId) return { ...l, items: nextTarget };
            return l;
          }),
        );
        if (!fromLookId) {
          setActiveRoom((prev) => (prev ? { ...prev, boardItems: nextSource } : prev));
        }
        setActiveLookId(toLookId);
        return;
      }

      await transferItemAcrossContainers({
        roomCode: activeRoom.roomCode,
        sourceLookId: fromLookId,
        nextSourceLookItems: fromLookId ? nextSource : undefined,
        targetLookId: toLookId,
        nextTargetLookItems: nextTarget,
        nextBoardItems: fromLookId ? undefined : nextSource,
      });
      setActiveLookId(toLookId);
      return;
    }

    // Moving from look to scratchpad
    const alreadyScratch = activeRoom.boardItems.some((i) => i.entryId === entryId);
    if (!alreadyScratch && activeRoom.boardItems.length >= MAX_SCRATCHPAD_ITEMS) {
      setError(`Vùng nháp tối đa ${MAX_SCRATCHPAD_ITEMS} món đồ.`);
      return;
    }
    const maxZ = activeRoom.boardItems.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
    const placed: RoomGarmentSnapshot = {
      ...moving,
      posX: clampNumber(destX, 40, 1920),
      posY: clampNumber(destY, 40, 1320),
      scale: moving.scale ?? 1,
      zIndex: Math.min(100, maxZ + 1),
    };
    const nextBoard = alreadyScratch
      ? activeRoom.boardItems.map((i) => (i.entryId === entryId ? placed : i))
      : [...activeRoom.boardItems, placed];

    if (isPreview) {
      setLooks((prev) =>
        prev.map((l) => (l.id === fromLookId ? { ...l, items: nextSource } : l)),
      );
      setActiveRoom((prev) => (prev ? { ...prev, boardItems: nextBoard } : prev));
      return;
    }

    await transferItemAcrossContainers({
      roomCode: activeRoom.roomCode,
      sourceLookId: fromLookId,
      nextSourceLookItems: fromLookId ? nextSource : undefined,
      nextBoardItems: nextBoard,
    });
  };

  const handleUpdateStickerTransform = async (
    lookId: string | null,
    entryId: string,
    patch: { scale?: number; bringFront?: boolean; remove?: boolean },
  ) => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    if (lookId) {
      const look = looks.find((l) => l.id === lookId);
      if (!look) return;
      const maxZ = look.items.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
      const nextItems = patch.remove
        ? look.items.filter((i) => i.entryId !== entryId)
        : look.items.map((i) => {
            if (i.entryId !== entryId) return i;
            const slot = defaultFrameSlotFor(i.category, look.items);
            return {
              ...i,
              posX: i.posX ?? slot.posX,
              posY: i.posY ?? slot.posY,
              scale: patch.scale ?? i.scale ?? slot.scale,
              zIndex: patch.bringFront ? Math.min(100, maxZ + 1) : (i.zIndex ?? slot.zIndex),
            };
          });
      if (isPreview) {
        setLooks((prev) =>
          prev.map((l) => (l.id === lookId ? { ...l, items: nextItems } : l)),
        );
        return;
      }
      await updateLookItems({ roomCode: activeRoom.roomCode, lookId, items: nextItems });
      return;
    }

    const maxZ = activeRoom.boardItems.reduce((m, i) => Math.max(m, i.zIndex ?? 0), 0);
    const nextBoard = patch.remove
      ? activeRoom.boardItems.filter((i) => i.entryId !== entryId)
      : activeRoom.boardItems.map((i) =>
          i.entryId === entryId
            ? {
                ...i,
                scale: patch.scale ?? i.scale ?? 1,
                zIndex: patch.bringFront ? Math.min(100, maxZ + 1) : (i.zIndex ?? 1),
              }
            : i,
        );
    if (isPreview) {
      setActiveRoom((prev) => (prev ? { ...prev, boardItems: nextBoard } : prev));
      return;
    }
    await updateBoardItems({ roomCode: activeRoom.roomCode, boardItems: nextBoard });
  };

  const handleToggleReaction = async (lookId: string, reaction: RoomVoteReaction) => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    const look = looks.find((l) => l.id === lookId);
    if (!look) return;
    const sig = computeLookSignature(look.items);
    const current = votes.find(
      (v) => v.lookId === lookId && v.uid === effectiveUid && v.boardSignature === sig,
    );
    const nextVote: RoomVote | null =
      current?.reaction === reaction
        ? null
        : {
            lookId,
            uid: effectiveUid,
            displayName: safeRoomDisplayName(effectiveName),
            reaction,
            boardSignature: sig,
            updatedAt: new Date(),
          };

    if (isPreview) {
      setVotes((prev) => {
        const without = prev.filter((v) => !(v.lookId === lookId && v.uid === effectiveUid));
        return nextVote ? [...without, nextVote] : without;
      });
      return;
    }

    try {
      await setVote({
        roomCode: activeRoom.roomCode,
        lookId,
        uid: effectiveUid,
        vote: nextVote,
      });
    } catch {
      setError('Không thể gửi bình chọn lúc này.');
    }
  };

  const handleSendComment = async (text: string, lookId: string | null): Promise<boolean> => {
    if (!activeRoom || activeRoom.status !== 'open') return false;
    if (isPreview) {
      const nextComment: RoomComment = {
        id: `c_${Date.now()}`,
        authorUid: effectiveUid,
        authorName: safeRoomDisplayName(effectiveName),
        text,
        lookId,
        createdAt: new Date(),
      };
      setComments((prev) => [nextComment, ...prev]);
      return true;
    }

    try {
      await addComment({
        roomCode: activeRoom.roomCode,
        authorUid: effectiveUid,
        authorName: effectiveName,
        text,
        lookId,
      });
      return true;
    } catch {
      setError('Không thể gửi góp ý lúc này.');
      return false;
    }
  };

  const handlePublishTryOn = async ({
    lookId,
    preview: roomPreview,
    nextCache,
    evictedPublicIds,
  }: {
    lookId: string;
    preview: RoomTryOnResult;
    nextCache: RoomTryOnResult[];
    evictedPublicIds: string[];
  }) => {
    if (!activeRoom) return;
    if (isPreview) {
      setLooks((prev) =>
        prev.map((l) => (l.id === lookId ? { ...l, tryOnPreview: roomPreview } : l)),
      );
      setActiveRoom((prev) =>
        prev ? { ...prev, tryOnPreview: roomPreview, tryOnCache: nextCache } : prev,
      );
      setActiveLookId(lookId);
      return;
    }

    const targetLook = looks.find((l) => l.id === lookId);
    const canUpdateLookPreview =
      isHost ||
      !targetLook?.tryOnPreview ||
      targetLook.tryOnPreview.createdByUid === effectiveUid;
    const canUpdateRoomPreview =
      isHost ||
      !activeRoom.tryOnPreview ||
      activeRoom.tryOnPreview.createdByUid === effectiveUid;

    await publishLookTryOnResult({
      roomCode: activeRoom.roomCode,
      lookId,
      preview: roomPreview,
      cache: nextCache,
      updateLookPreview: canUpdateLookPreview,
      updateRoomPreview: canUpdateRoomPreview,
    });
    setActiveLookId(lookId);
    for (const pid of evictedPublicIds) {
      if (isOwnedRoomTryOnPublicId(pid, effectiveUid)) {
        void deleteGarmentMedia(pid).catch(() => {});
      }
    }
  };

  const handleClearLookTryOn = async (
    look: RoomOutfitLook,
    targetResult: RoomTryOnResult,
  ) => {
    if (!activeRoom || activeRoom.status !== 'open') return;
    const remainingCache = activeRoom.tryOnCache.filter(
      (c) => c.cacheKey !== targetResult.cacheKey,
    );

    const isLookHead = look.tryOnPreview?.cacheKey === targetResult.cacheKey;
    const shouldClearRoomPreview = Boolean(
      activeRoom.tryOnPreview &&
        activeRoom.tryOnPreview.cacheKey === targetResult.cacheKey &&
        (isHost || activeRoom.tryOnPreview.createdByUid === effectiveUid),
    );

    const canMemberUpdateCache = isHost || targetResult.createdByUid === effectiveUid;

    if (isPreview) {
      if (isLookHead) {
        setLooks((prev) =>
          prev.map((l) => (l.id === look.id ? { ...l, tryOnPreview: null } : l)),
        );
      }
      setActiveRoom((prev) =>
        prev
          ? {
              ...prev,
              tryOnPreview: shouldClearRoomPreview ? null : prev.tryOnPreview,
              tryOnCache: canMemberUpdateCache ? remainingCache : prev.tryOnCache,
            }
          : prev,
      );
      return;
    }

    try {
      if (isLookHead) {
        await clearLookTryOnResult({
          roomCode: activeRoom.roomCode,
          lookId: look.id,
          clearRoomPreview: shouldClearRoomPreview,
          nextRoomCache: canMemberUpdateCache ? remainingCache : undefined,
        });
      } else if (canMemberUpdateCache) {
        await updateRoomTryOnCacheOnly({
          roomCode: activeRoom.roomCode,
          cache: remainingCache,
        });
      }
      if (
        targetResult.createdByUid === effectiveUid &&
        isOwnedRoomTryOnPublicId(targetResult.resultPublicId, effectiveUid)
      ) {
        void deleteGarmentMedia(targetResult.resultPublicId!).catch(() => {});
      }
    } catch (err) {
      console.error('[FittingRoom] handleClearLookTryOn error:', err);
      setError('Không thể gỡ ảnh thử đồ khỏi khung.');
    }
  };

  const handleCopyRoomCode = async (code: string) => {
    try {
      await navigator.clipboard.writeText(code);
      setCopiedCode(true);
      window.setTimeout(() => setCopiedCode(false), 1800);
    } catch {
      // Ignore clipboard failures
    }
  };

  // --- Lobby View ---
  if (!activeRoom) {
    return (
      <div className="mx-auto max-w-[1120px] px-4 py-6 sm:px-8 sm:py-8">
        <header className="mb-8 grid items-center gap-6 rounded-[28px] border border-sand bg-surface p-6 shadow-sm md:grid-cols-[minmax(0,1fr)_220px] sm:p-8">
          <div>
            <p className="m-0 text-sm font-semibold uppercase tracking-[0.12em] text-terra-ink">
              Chương 04 · Phòng thay đồ chung
            </p>
            <h1 className="m-0 mt-1.5 font-serif text-3xl text-ink sm:text-4xl">
              Cùng bạn bè ghép đồ &amp; chấm điểm
            </h1>
            <p className="m-0 mt-2 max-w-[540px] text-sm leading-relaxed text-umber">
              Mở một phòng riêng lấy mã 6 ký tự, mọi người cùng kéo ghép nhiều bộ đồ theo thời gian
              thực rồi bấm mặc thử AI chiếu thẳng lên khung.
            </p>
          </div>
          <div className="hidden overflow-hidden rounded-2xl border border-sand bg-stone md:block">
            <img
              src="/assets/atelier/fitting_room_curtain.png"
              alt="Cánh rèm phòng thay đồ Atelier"
              className="h-40 w-full object-cover"
            />
          </div>
        </header>

        {notice && (
          <div
            role="status"
            className="mb-6 flex items-center justify-between gap-3 rounded-2xl border border-sand bg-stone px-4 py-3 text-sm text-ink"
          >
            <span>{notice}</span>
            <button
              type="button"
              onClick={() => setNotice(null)}
              className="min-h-[36px] shrink-0 text-xs font-semibold underline cursor-pointer bg-transparent border-0 text-ink"
            >
              Đóng
            </button>
          </div>
        )}

        {error && (
          <div
            role="alert"
            className="mb-6 flex items-center justify-between gap-3 rounded-2xl border border-danger/25 bg-danger-bg px-4 py-3 text-sm text-danger"
          >
            <span>{error}</span>
            <button
              type="button"
              onClick={() => setError(null)}
              className="text-xs font-semibold underline cursor-pointer bg-transparent border-0"
            >
              Đóng
            </button>
          </div>
        )}

        <div className="grid gap-6 md:grid-cols-2">
          {/* Create Room Card */}
          <form
            onSubmit={handleCreateRoom}
            className="flex flex-col justify-between rounded-3xl border border-sand bg-surface p-6 shadow-sm"
          >
            <div className="space-y-4">
              <div className="flex items-center gap-2.5">
                <span className="flex h-10 w-10 items-center justify-center rounded-full bg-terra-wash text-terra-ink">
                  <Plus className="h-5 w-5" aria-hidden="true" />
                </span>
                <div>
                  <h2 className="m-0 font-serif text-xl text-ink">Mở phòng mới</h2>
                  <p className="m-0 text-[13px] text-umber">Tạo mã 6 ký tự &amp; mã QR mời bạn</p>
                </div>
              </div>

              <div>
                <label htmlFor="room-create-title" className="block text-[13px] font-medium text-umber">
                  Tên buổi phối đồ
                </label>
                <input
                  id="room-create-title"
                  type="text"
                  maxLength={80}
                  value={createTitle}
                  onChange={(e) => setCreateTitle(e.target.value)}
                  placeholder="Ví dụ: Chọn đồ đi Đà Lạt cuối tuần"
                  className="mt-1.5 min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber sm:text-sm"
                />
              </div>

              <label className="flex cursor-pointer items-start gap-3 rounded-2xl border border-sand bg-alabaster p-3.5 text-[13px]">
                <input
                  type="checkbox"
                  checked={allowGuestContribute}
                  onChange={(e) => setAllowGuestContribute(e.target.checked)}
                  className="mt-0.5 h-5 w-5 shrink-0 accent-espresso"
                />
                <span className="leading-relaxed text-ink">
                  Cho bạn bè góp thêm quần áo từ tủ của họ (ai cũng có thể mặc thử AI).
                </span>
              </label>
            </div>

            <ShimmerCta type="submit" disabled={busy} className="mt-6 w-full">
              {busy ? (
                <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
              ) : (
                <DoorOpen className="h-4 w-4" aria-hidden="true" />
              )}
              <span>{busy ? 'Đang tạo phòng…' : 'Tạo phòng & lấy mã mời'}</span>
            </ShimmerCta>
          </form>

          {/* Join Room Card */}
          <form
            onSubmit={(e) => {
              e.preventDefault();
              void handleJoinByCode(joinInput);
            }}
            className="flex flex-col justify-between rounded-3xl border border-sand bg-surface p-6 shadow-sm"
          >
            <div className="space-y-4">
              <div className="flex items-center gap-2.5">
                <span className="flex h-10 w-10 items-center justify-center rounded-full bg-stone text-ink">
                  <Users className="h-5 w-5" aria-hidden="true" />
                </span>
                <div>
                  <h2 className="m-0 font-serif text-xl text-ink">Vào phòng bằng mã</h2>
                  <p className="m-0 text-[13px] text-umber">
                    Nhập mã 6 ký tự hoặc dán đường link bạn bè gửi
                  </p>
                </div>
              </div>

              <div>
                <label htmlFor="room-join-code" className="block text-[13px] font-medium text-umber">
                  Mã phòng hoặc link mời
                </label>
                <input
                  id="room-join-code"
                  type="text"
                  value={joinInput}
                  onChange={(e) => setJoinInput(e.target.value)}
                  placeholder="Ví dụ: DEMO26 hoặc https://.../app/rooms/..."
                  className="mt-1.5 min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber sm:text-sm"
                />
              </div>
            </div>

            <button type="submit" disabled={busy} className="btn-secondary mt-6 w-full">
              <span>Vào phòng ngay</span>
            </button>
          </form>
        </div>

        {/* Hosted Open Rooms */}
        <section className="mt-8 space-y-3" aria-label="Phòng bạn đang mở">
          <h2 className="m-0 font-serif text-xl text-ink">Phòng bạn đang mở</h2>
          {loadingLobby ? (
            <AtelierScanBeam
              variant="card"
              label="Đang tải danh sách phòng của bạn…"
            />
          ) : hostedRooms.length === 0 ? (
            <p className="rounded-2xl border border-sand bg-surface p-5 text-sm text-umber">
              Bạn chưa mở phòng nào. Hãy tạo phòng mới ở trên để rủ bạn bè vào phối đồ.
            </p>
          ) : (
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
              {hostedRooms.map((r) => {
                const isConfirming = confirmLobbyCloseCode === r.roomCode;
                const isClosingThis = closingLobbyCode === r.roomCode;
                return (
                  <div
                    key={r.roomCode}
                    className="flex flex-col justify-between gap-3 rounded-2xl border border-sand bg-surface p-4"
                  >
                    <div className="flex items-center justify-between gap-3">
                      <div className="min-w-0">
                        <p className="m-0 truncate font-serif text-base font-medium text-ink">
                          {r.title}
                        </p>
                        <p className="m-0 mt-0.5 text-xs text-umber tabular-nums">
                          Mã #{r.roomCode}
                          {r.activeLookCount != null ? ` · ${r.activeLookCount} bộ` : ''}
                        </p>
                      </div>
                      <div className="flex shrink-0 items-center gap-2">
                        <button
                          type="button"
                          onClick={() => void handleJoinByCode(r.roomCode)}
                          className="btn-secondary !min-h-[44px] !px-4 text-xs shrink-0"
                        >
                          Vào lại
                        </button>
                        <button
                          type="button"
                          onClick={() =>
                            setConfirmLobbyCloseCode(isConfirming ? null : r.roomCode)
                          }
                          aria-label={`Đóng phòng ${r.title}`}
                          title="Đóng phòng này"
                          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-danger/30 bg-alabaster text-danger transition-colors hover:bg-danger-bg cursor-pointer"
                        >
                          <Trash2 className="h-4 w-4" aria-hidden="true" />
                        </button>
                      </div>
                    </div>

                    {isConfirming && (
                      <div className="space-y-2.5 rounded-xl border border-danger/25 bg-danger-bg p-3">
                        <p className="m-0 text-xs font-medium text-danger">
                          Đóng phòng #{r.roomCode} và dọn ảnh thử đồ?
                        </p>
                        <div className="flex gap-2">
                          <button
                            type="button"
                            disabled={isClosingThis}
                            onClick={() => setConfirmLobbyCloseCode(null)}
                            className="btn-secondary !min-h-[44px] flex-1 !px-3 text-xs"
                          >
                            Hủy
                          </button>
                          <button
                            type="button"
                            disabled={isClosingThis}
                            onClick={() => void handleCloseRoomFromLobby(r)}
                            className="inline-flex min-h-[44px] flex-1 items-center justify-center rounded-full bg-danger px-3 text-xs font-medium text-surface cursor-pointer disabled:opacity-55"
                          >
                            {isClosingThis ? 'Đang đóng…' : 'Xác nhận đóng'}
                          </button>
                        </div>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </section>
      </div>
    );
  }

  // --- Inside Room Workspace ---
  const commentCountsByLook: Record<string, number> = {};
  for (const c of comments) {
    if (c.lookId) {
      commentCountsByLook[c.lookId] = (commentCountsByLook[c.lookId] ?? 0) + 1;
    }
  }
  const activeLookEntryIds = new Set(activeLook?.items.map((i) => i.entryId) ?? []);

  return (
    <div className="flex h-[calc(100dvh-64px-76px)] flex-col overflow-hidden bg-alabaster md:h-[calc(100vh-64px)]">
      {/* Room Top Bar */}
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-sand bg-surface px-3 py-2 sm:px-5">
        <div className="flex min-w-0 items-center gap-2">
          <button
            type="button"
            onClick={() => void handleLeaveRoom()}
            aria-label="Rời phòng về sảnh chờ"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
          >
            <ArrowLeft className="h-4 w-4" aria-hidden="true" />
          </button>

          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <h1 className="m-0 truncate font-serif text-base font-semibold text-ink sm:text-lg">
                {activeRoom.title}
              </h1>
              <button
                type="button"
                onClick={() => void handleCopyRoomCode(activeRoom.roomCode)}
                title="Bấm để sao chép mã phòng"
                className="inline-flex min-h-[32px] shrink-0 items-center gap-1 rounded-full border border-sand bg-stone px-2.5 text-xs font-semibold text-ink tabular-nums hover:border-terra cursor-pointer"
              >
                <span>#{activeRoom.roomCode}</span>
                {copiedCode ? (
                  <Check className="h-3 w-3 text-sage" aria-hidden="true" />
                ) : (
                  <Copy className="h-3 w-3 text-umber" aria-hidden="true" />
                )}
              </button>
            </div>
            <p className="m-0 text-xs font-medium text-umber tabular-nums">
              {members.length} thành viên · {looks.length}/{MAX_LOOKS} bộ phối
            </p>
          </div>
        </div>

        <div className="flex items-center gap-1.5">
          {/* Member Avatars */}
          <div className="hidden items-center -space-x-1.5 pr-1 sm:flex">
            {members.slice(0, 4).map((m) => (
              <span
                key={m.uid}
                title={`${m.displayName}${m.role === 'host' ? ' (Chủ phòng)' : ''}`}
                className="flex h-8 w-8 items-center justify-center rounded-full border-2 border-surface bg-terra-wash text-xs font-semibold text-terra-ink"
              >
                {m.displayName[0]?.toUpperCase() ?? 'T'}
              </span>
            ))}
          </div>

          <button
            type="button"
            onClick={() => setInviteOpen(true)}
            className="btn-secondary !min-h-[44px] !px-3.5 text-xs"
          >
            <UserPlus className="h-4 w-4" aria-hidden="true" />
            <span>Mời bạn</span>
          </button>

          {isHost && (
            <button
              type="button"
              onClick={() => setSettingsOpen(true)}
              aria-label="Cài đặt phòng"
              className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
            >
              <Settings className="h-4 w-4" aria-hidden="true" />
            </button>
          )}
        </div>
      </div>

      {/* Closed room or error banner */}
      {activeRoom.status === 'closed' && (
        <div
          role="status"
          className="flex items-center justify-center gap-2 border-b border-sand bg-stone px-4 py-2 text-xs font-medium text-ink"
        >
          <Lock className="h-3.5 w-3.5 text-umber" aria-hidden="true" />
          <span>Phòng này đã được chủ phòng đóng (chỉ xem).</span>
        </div>
      )}

      {error && (
        <div
          role="alert"
          className="flex items-center justify-between gap-2 border-b border-danger/25 bg-danger-bg px-4 py-2 text-xs text-danger"
        >
          <span>{error}</span>
          <button
            type="button"
            onClick={() => setError(null)}
            className="font-semibold underline cursor-pointer bg-transparent border-0"
          >
            Đóng
          </button>
        </div>
      )}

      {/* Workspace Body: Left Garment Panel + Moodboard Canvas */}
      <div className="relative flex min-h-0 flex-1 overflow-hidden">
        <RoomGarmentPanel
          open={isDockOpen}
          isRoomOpen={activeRoom.status === 'open'}
          canContributeOwn={canContributeOwn}
          rackItems={rackItems}
          ownItems={ownGarments}
          activeLookTitle={activeLook?.title ?? 'Bộ #1'}
          activeLookEntryIds={activeLookEntryIds}
          onSelectRackItem={(item) => void handleSelectRackItem(item)}
          onSelectOwnItem={(item) => void handleSelectOwnItem(item)}
          onClose={() => setIsDockOpen(false)}
        />

        <div className="min-w-0 flex-1">
          <RoomMoodboardCanvas
            room={activeRoom}
            looks={looks}
            members={members}
            votes={votes}
            commentCountsByLook={commentCountsByLook}
            activeLookId={activeLook?.id ?? null}
            currentUserUid={effectiveUid}
            isHost={isHost}
            isDockOpen={isDockOpen}
            onSelectLook={setActiveLookId}
            onCreateLook={() => void handleCreateLook()}
            onDeleteLook={(id) => void handleDeleteLook(id)}
            onMoveLookFrame={(id, x, y) => void handleMoveLookFrame(id, x, y)}
            onMoveStickerAcross={(p) => void handleMoveStickerAcross(p)}
            onUpdateStickerScale={(lookId, entryId, scale) =>
              void handleUpdateStickerTransform(lookId, entryId, { scale })
            }
            onBringStickerToFront={(lookId, entryId) =>
              void handleUpdateStickerTransform(lookId, entryId, { bringFront: true })
            }
            onRemoveSticker={(lookId, entryId) =>
              void handleUpdateStickerTransform(lookId, entryId, { remove: true })
            }
            onDropExternalItem={(payload, targetLookId, x, y) =>
              void handleDropExternalItem(payload, targetLookId, x, y)
            }
            onToggleReaction={(lookId, reaction) => void handleToggleReaction(lookId, reaction)}
            onOpenCommentsForLook={(look) => {
              setCommentsFocusLook(look);
              setCommentsOpen(true);
            }}
            onOpenTryOnForLook={(look) => setTryOnLook(look)}
            onClearLookTryOn={(look, result) => void handleClearLookTryOn(look, result)}
            onToggleDock={() => setIsDockOpen((v) => !v)}
            onOpenCommentsDrawer={() => {
              setCommentsFocusLook(activeLook);
              setCommentsOpen(true);
            }}
          />
        </div>
      </div>

      {/* Drawers & Modals */}
      <RoomCommentsDrawer
        open={commentsOpen}
        isRoomOpen={activeRoom.status === 'open'}
        comments={comments}
        looks={looks}
        focusLook={commentsFocusLook}
        onSendComment={handleSendComment}
        onClose={() => setCommentsOpen(false)}
      />

      <RoomInviteDialog
        open={inviteOpen}
        roomCode={activeRoom.roomCode}
        roomTitle={activeRoom.title}
        onClose={() => setInviteOpen(false)}
      />

      <RoomSettingsDialog
        open={settingsOpen}
        room={activeRoom}
        onToggleGuestContribute={(next) => {
          if (isPreview) {
            setActiveRoom((prev) =>
              prev ? { ...prev, allowGuestContribute: next } : prev,
            );
            return;
          }
          void updateRoomSettings({
            roomCode: activeRoom.roomCode,
            allowGuestContribute: next,
          }).catch(() => setError('Không thể cập nhật quyền góp đồ.'));
        }}
        onCloseRoom={async () => {
          const closedRoom = activeRoom;
          const closedCode = closedRoom.roomCode;
          if (isPreview) {
            setHostedRooms((prev) => prev.filter((r) => r.roomCode !== closedCode));
            resetActiveRoomUi();
            setNotice(`Đã đóng phòng #${closedCode} và quay về sảnh chờ.`);
            return true;
          }
          closingBySelfRef.current = closedCode;
          try {
            await updateRoomSettings({
              roomCode: closedCode,
              status: 'closed',
            });
            cleanupOwnedRoomTryOnCache(closedRoom);
            setHostedRooms((prev) => prev.filter((r) => r.roomCode !== closedCode));
            resetActiveRoomUi();
            setNotice(`Đã đóng phòng #${closedCode} và dọn ảnh thử đồ.`);
            navigate('/app/rooms', { replace: true });
            if (user) {
              void loadHostedOpenRooms(user.uid)
                .then(setHostedRooms)
                .catch(() => {});
            }
            return true;
          } catch {
            closingBySelfRef.current = null;
            setError('Không thể đóng phòng lúc này. Vui lòng thử lại.');
            return false;
          }
        }}
        onClose={() => setSettingsOpen(false)}
      />

      <RoomTryOnModal
        open={Boolean(tryOnLook)}
        room={activeRoom}
        look={tryOnLook}
        currentUserUid={effectiveUid}
        isPreview={isPreview}
        onPublishResult={handlePublishTryOn}
        onClose={() => setTryOnLook(null)}
      />
    </div>
  );
}
