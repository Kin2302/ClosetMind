import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  type DragEvent,
  type PointerEvent as ReactPointerEvent,
  type WheelEvent,
} from 'react';
import {
  ArrowUpToLine,
  ChevronRight,
  Crown,
  Flame,
  Heart,
  Maximize2,
  MessageCircle,
  Minus,
  Move,
  PanelLeft,
  Plus,
  Shirt,
  Sparkles,
  Trash2,
  X,
} from 'lucide-react';
import { AtelierModalBackdrop, BurstReactionButton } from '../motion/AtelierMotion';
import {
  AI_WING_CARD_WIDTH,
  AI_WING_SINGLE_WIDTH,
  clampNumber,
  computeLookSignature,
  defaultFrameSlotFor,
  FRAME_BODY_HEIGHT,
  FRAME_FOOTER_HEIGHT,
  FRAME_HEADER_HEIGHT,
  FRAME_TOTAL_HEIGHT,
  FRAME_WIDTH,
  getAiWingWidth,
  getLookTryOnResults,
  MAX_LOOKS,
  MOODBOARD_HEIGHT,
  MOODBOARD_WIDTH,
  resolveNonOverlappingFrameOrigins,
  resolveSafeLookFrameOrigin,
  resolveSnapshotImageUrl,
  type FittingRoom,
  type RoomGarmentSnapshot,
  type RoomMember,
  type RoomOutfitLook,
  type RoomTryOnResult,
  type RoomVote,
  type RoomVoteReaction,
} from '../../data/fittingRoomModels';
import { isTryOnClothingSupported } from '../../data/tryOnModels';

export interface CanvasDropPayload {
  source: 'rack' | 'own';
  garmentId: string;
}

interface SelectedSticker {
  entryId: string;
  lookId: string | null;
}

const INITIAL_OFFSET_X = -56;
const INITIAL_OFFSET_Y = -64;
const MIN_SCALE = 0.35;
const MAX_SCALE = 1.6;
const DRAG_THRESHOLD_PX = 4;

export function RoomMoodboardCanvas({
  room,
  looks,
  members,
  votes,
  commentCountsByLook,
  activeLookId,
  currentUserUid,
  isHost,
  isDockOpen,
  onSelectLook,
  onCreateLook,
  onDeleteLook,
  onMoveLookFrame,
  onMoveStickerAcross,
  onUpdateStickerScale,
  onBringStickerToFront,
  onRemoveSticker,
  onDropExternalItem,
  onToggleReaction,
  onOpenCommentsForLook,
  onOpenTryOnForLook,
  onClearLookTryOn,
  onToggleDock,
  onOpenCommentsDrawer,
}: {
  room: FittingRoom;
  looks: readonly RoomOutfitLook[];
  members: readonly RoomMember[];
  votes: readonly RoomVote[];
  commentCountsByLook: Record<string, number>;
  activeLookId: string | null;
  currentUserUid: string;
  isHost: boolean;
  isDockOpen: boolean;
  onSelectLook: (lookId: string) => void;
  onCreateLook: () => void;
  onDeleteLook: (lookId: string) => void;
  onMoveLookFrame: (lookId: string, frameX: number, frameY: number) => void;
  onMoveStickerAcross: (params: {
    entryId: string;
    fromLookId: string | null;
    toLookId: string | null;
    destX: number;
    destY: number;
  }) => void;
  onUpdateStickerScale: (lookId: string | null, entryId: string, nextScale: number) => void;
  onBringStickerToFront: (lookId: string | null, entryId: string) => void;
  onRemoveSticker: (lookId: string | null, entryId: string) => void;
  onDropExternalItem: (
    payload: CanvasDropPayload,
    targetLookId: string | null,
    x: number,
    y: number,
  ) => void;
  onToggleReaction: (lookId: string, reaction: RoomVoteReaction) => void;
  onOpenCommentsForLook: (look: RoomOutfitLook) => void;
  onOpenTryOnForLook: (look: RoomOutfitLook) => void;
  onClearLookTryOn: (look: RoomOutfitLook, targetResult: RoomTryOnResult) => void;
  onToggleDock: () => void;
  onOpenCommentsDrawer: () => void;
}) {
  const isRoomOpen = room.status === 'open';
  const viewportRef = useRef<HTMLDivElement>(null);
  const surfaceRef = useRef<HTMLDivElement>(null);
  const transformRef = useRef({ x: INITIAL_OFFSET_X, y: INITIAL_OFFSET_Y, scale: 1 });
  const [zoomPct, setZoomPct] = useState(100);

  const [selectedSticker, setSelectedSticker] = useState<SelectedSticker | null>(null);
  const [collapsedWings, setCollapsedWings] = useState<Record<string, boolean>>({});
  const [lightboxEntry, setLightboxEntry] = useState<{
    lookTitle: string;
    result: RoomTryOnResult;
    creatorName: string;
  } | null>(null);
  const [hoveredLookId, setHoveredLookId] = useState<string | null>(null);

  // Local 60fps drag states
  const frameElRefs = useRef<Record<string, HTMLDivElement | null>>({});
  const stickerElRefs = useRef<Record<string, HTMLDivElement | null>>({});

  const panStateRef = useRef<{
    pointerId: number;
    startClientX: number;
    startClientY: number;
    startX: number;
    startY: number;
  } | null>(null);

  const activePointersRef = useRef<Map<number, { x: number; y: number }>>(new Map());
  const pinchStartRef = useRef<{
    distance: number;
    scale: number;
    midX: number;
    midY: number;
    tx: number;
    ty: number;
  } | null>(null);

  const frameDragRef = useRef<{
    lookId: string;
    pointerId: number;
    startClientX: number;
    startClientY: number;
    originX: number;
    originY: number;
    currentX: number;
    currentY: number;
    moved: boolean;
  } | null>(null);

  const stickerDragRef = useRef<{
    entryId: string;
    fromLookId: string | null;
    pointerId: number;
    startClientX: number;
    startClientY: number;
    startCanvasX: number;
    startCanvasY: number;
    currentCanvasX: number;
    currentCanvasY: number;
    moved: boolean;
  } | null>(null);

  const applyTransform = useCallback((x: number, y: number, scale: number) => {
    const safeScale = clampNumber(scale, MIN_SCALE, MAX_SCALE);
    transformRef.current = { x, y, scale: safeScale };
    if (surfaceRef.current) {
      surfaceRef.current.style.transform = `translate3d(${x}px, ${y}px, 0) scale(${safeScale})`;
    }
    setZoomPct(Math.round(safeScale * 100));
  }, []);

  useEffect(() => {
    applyTransform(INITIAL_OFFSET_X, INITIAL_OFFSET_Y, 1);
  }, [room.roomCode, applyTransform]);

  // Auto-open AI projection wing when a new Try-On result arrives for a look
  const prevTryOnCountsRef = useRef<Record<string, number>>({});
  useEffect(() => {
    setCollapsedWings((prev) => {
      let changed = false;
      const next = { ...prev };
      for (const look of looks) {
        const count = getLookTryOnResults(look, room.tryOnCache).length;
        const prevCount = prevTryOnCountsRef.current[look.id] ?? 0;
        if (count > prevCount && next[look.id]) {
          next[look.id] = false;
          changed = true;
        }
        prevTryOnCountsRef.current[look.id] = count;
      }
      return changed ? next : prev;
    });
  }, [looks, room.tryOnCache]);

  const openWingWidths = useMemo(() => {
    const widths: Record<string, number> = {};
    for (const look of looks) {
      const wingResults = getLookTryOnResults(look, room.tryOnCache);
      const isWingOpen = wingResults.length > 0 && !collapsedWings[look.id];
      widths[look.id] = getAiWingWidth(wingResults.length, isWingOpen);
    }
    return widths;
  }, [looks, room.tryOnCache, collapsedWings]);

  const effectiveOrigins = useMemo(
    () => resolveNonOverlappingFrameOrigins(looks, openWingWidths),
    [looks, openWingWidths],
  );

  const frameOriginOf = useCallback(
    (look: RoomOutfitLook, index: number) => {
      return effectiveOrigins[look.id] ?? resolveSafeLookFrameOrigin(look, index);
    },
    [effectiveOrigins],
  );

  const clientToScene = useCallback((clientX: number, clientY: number) => {
    const rect = viewportRef.current?.getBoundingClientRect();
    if (!rect) return { x: 200, y: 200 };
    const { x: tx, y: ty, scale } = transformRef.current;
    return {
      x: (clientX - rect.left - tx) / scale,
      y: (clientY - rect.top - ty) / scale,
    };
  }, []);

  const hitTestFrameBody = useCallback(
    (sceneX: number, sceneY: number): string | null => {
      for (let i = looks.length - 1; i >= 0; i--) {
        const look = looks[i];
        const origin = frameOriginOf(look, i);
        if (
          sceneX >= origin.x &&
          sceneX <= origin.x + FRAME_WIDTH &&
          sceneY >= origin.y + FRAME_HEADER_HEIGHT &&
          sceneY <= origin.y + FRAME_HEADER_HEIGHT + FRAME_BODY_HEIGHT
        ) {
          return look.id;
        }
      }
      return null;
    },
    [looks, frameOriginOf],
  );

  const fitAllFrames = useCallback(() => {
    const rect = viewportRef.current?.getBoundingClientRect();
    if (!rect || looks.length === 0) return;

    let minX = Infinity;
    let minY = Infinity;
    let maxX = -Infinity;
    let maxY = -Infinity;

    looks.forEach((look, idx) => {
      const origin = frameOriginOf(look, idx);
      const wingWidth = openWingWidths[look.id] ?? 0;
      minX = Math.min(minX, origin.x);
      minY = Math.min(minY, origin.y);
      maxX = Math.max(maxX, origin.x + FRAME_WIDTH + wingWidth);
      maxY = Math.max(maxY, origin.y + FRAME_TOTAL_HEIGHT);
    });

    const usableHeight = Math.max(220, rect.height - 96);
    const contentW = maxX - minX + 72;
    const contentH = maxY - minY + 56;
    const nextScale = clampNumber(
      Math.min(rect.width / contentW, usableHeight / contentH),
      MIN_SCALE,
      1,
    );

    const centerX = (minX + maxX) / 2;
    const centerY = (minY + maxY) / 2;
    const tx = rect.width / 2 - centerX * nextScale;
    const ty = usableHeight / 2 - centerY * nextScale + 12;
    applyTransform(tx, ty, nextScale);
  }, [looks, openWingWidths, frameOriginOf, applyTransform]);

  const autoFittedRoomRef = useRef<string | null>(null);
  useEffect(() => {
    autoFittedRoomRef.current = null;
  }, [room.roomCode]);

  useEffect(() => {
    if (looks.length < 2) return;
    if (autoFittedRoomRef.current === room.roomCode) return;
    autoFittedRoomRef.current = room.roomCode;
    const raf = window.requestAnimationFrame(() => {
      fitAllFrames();
    });
    return () => window.cancelAnimationFrame(raf);
  }, [room.roomCode, looks.length, fitAllFrames]);

  const zoomAtCenter = useCallback(
    (nextScaleRaw: number) => {
      const rect = viewportRef.current?.getBoundingClientRect();
      const { x: tx, y: ty, scale: oldScale } = transformRef.current;
      const nextScale = clampNumber(nextScaleRaw, MIN_SCALE, MAX_SCALE);
      if (!rect) {
        applyTransform(tx, ty, nextScale);
        return;
      }
      const cx = rect.width / 2;
      const cy = rect.height / 2;
      const sceneX = (cx - tx) / oldScale;
      const sceneY = (cy - ty) / oldScale;
      applyTransform(cx - sceneX * nextScale, cy - sceneY * nextScale, nextScale);
    },
    [applyTransform],
  );

  // Wheel pan & Ctrl/Meta zoom
  const handleWheel = (e: WheelEvent<HTMLDivElement>) => {
    const rect = viewportRef.current?.getBoundingClientRect();
    if (!rect) return;
    const { x: tx, y: ty, scale } = transformRef.current;

    if (e.ctrlKey || e.metaKey) {
      e.preventDefault();
      const factor = e.deltaY < 0 ? 1.1 : 0.9;
      const nextScale = clampNumber(scale * factor, MIN_SCALE, MAX_SCALE);
      const pointerX = e.clientX - rect.left;
      const pointerY = e.clientY - rect.top;
      const sceneX = (pointerX - tx) / scale;
      const sceneY = (pointerY - ty) / scale;
      applyTransform(pointerX - sceneX * nextScale, pointerY - sceneY * nextScale, nextScale);
      return;
    }

    applyTransform(tx - e.deltaX, ty - e.deltaY, scale);
  };

  // Surface pan + touch pinch
  const handleViewportPointerDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    activePointersRef.current.set(e.pointerId, { x: e.clientX, y: e.clientY });

    if (activePointersRef.current.size === 2) {
      panStateRef.current = null;
      const pts = Array.from(activePointersRef.current.values());
      const dist = Math.hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y);
      const rect = viewportRef.current?.getBoundingClientRect();
      const midX = ((pts[0].x + pts[1].x) / 2) - (rect?.left ?? 0);
      const midY = ((pts[0].y + pts[1].y) / 2) - (rect?.top ?? 0);
      pinchStartRef.current = {
        distance: Math.max(10, dist),
        scale: transformRef.current.scale,
        midX,
        midY,
        tx: transformRef.current.x,
        ty: transformRef.current.y,
      };
      return;
    }

    if (e.button !== 0 && e.pointerType === 'mouse') return;
    if (frameDragRef.current || stickerDragRef.current) return;

    setSelectedSticker(null);
    panStateRef.current = {
      pointerId: e.pointerId,
      startClientX: e.clientX,
      startClientY: e.clientY,
      startX: transformRef.current.x,
      startY: transformRef.current.y,
    };
    e.currentTarget.setPointerCapture(e.pointerId);
  };

  const handleViewportPointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (activePointersRef.current.has(e.pointerId)) {
      activePointersRef.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    }

    if (activePointersRef.current.size === 2 && pinchStartRef.current) {
      const pts = Array.from(activePointersRef.current.values());
      const dist = Math.hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y);
      const ratio = dist / pinchStartRef.current.distance;
      const nextScale = clampNumber(pinchStartRef.current.scale * ratio, MIN_SCALE, MAX_SCALE);
      const sceneX = (pinchStartRef.current.midX - pinchStartRef.current.tx) / pinchStartRef.current.scale;
      const sceneY = (pinchStartRef.current.midY - pinchStartRef.current.ty) / pinchStartRef.current.scale;
      applyTransform(
        pinchStartRef.current.midX - sceneX * nextScale,
        pinchStartRef.current.midY - sceneY * nextScale,
        nextScale,
      );
      return;
    }

    const pan = panStateRef.current;
    if (pan && pan.pointerId === e.pointerId) {
      const dx = e.clientX - pan.startClientX;
      const dy = e.clientY - pan.startClientY;
      applyTransform(pan.startX + dx, pan.startY + dy, transformRef.current.scale);
    }
  };

  const handleViewportPointerUp = (e: ReactPointerEvent<HTMLDivElement>) => {
    activePointersRef.current.delete(e.pointerId);
    if (activePointersRef.current.size < 2) {
      pinchStartRef.current = null;
    }
    if (panStateRef.current?.pointerId === e.pointerId) {
      panStateRef.current = null;
      if (e.currentTarget.hasPointerCapture(e.pointerId)) {
        e.currentTarget.releasePointerCapture(e.pointerId);
      }
    }
  };

  // Frame drag handlers (header)
  const handleFrameHeaderPointerDown = (
    e: ReactPointerEvent<HTMLDivElement>,
    look: RoomOutfitLook,
    index: number,
  ) => {
    e.stopPropagation();
    onSelectLook(look.id);
    if (!isRoomOpen) return;
    if (e.button !== 0 && e.pointerType === 'mouse') return;

    const origin = frameOriginOf(look, index);
    frameDragRef.current = {
      lookId: look.id,
      pointerId: e.pointerId,
      startClientX: e.clientX,
      startClientY: e.clientY,
      originX: origin.x,
      originY: origin.y,
      currentX: origin.x,
      currentY: origin.y,
      moved: false,
    };
    e.currentTarget.setPointerCapture(e.pointerId);
  };

  const handleFrameHeaderPointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const drag = frameDragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    const rawDx = e.clientX - drag.startClientX;
    const rawDy = e.clientY - drag.startClientY;
    if (!drag.moved && Math.hypot(rawDx, rawDy) < DRAG_THRESHOLD_PX) return;
    drag.moved = true;

    const scale = transformRef.current.scale;
    const nextX = clampNumber(drag.originX + rawDx / scale, 24, 1660);
    const nextY = clampNumber(drag.originY + rawDy / scale, 40, 920);
    drag.currentX = nextX;
    drag.currentY = nextY;

    const el = frameElRefs.current[drag.lookId];
    if (el) {
      el.style.transform = `translate3d(${nextX}px, ${nextY}px, 0)`;
    }
  };

  const handleFrameHeaderPointerUp = (e: ReactPointerEvent<HTMLDivElement>) => {
    const drag = frameDragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    frameDragRef.current = null;
    if (e.currentTarget.hasPointerCapture(e.pointerId)) {
      e.currentTarget.releasePointerCapture(e.pointerId);
    }
    if (drag.moved) {
      onMoveLookFrame(drag.lookId, drag.currentX, drag.currentY);
    }
  };

  // Sticker drag handlers (inside frame or on scratchpad)
  const handleStickerPointerDown = (
    e: ReactPointerEvent<HTMLDivElement>,
    item: RoomGarmentSnapshot,
    lookId: string | null,
    originX: number,
    originY: number,
  ) => {
    e.stopPropagation();
    if (lookId) onSelectLook(lookId);
    setSelectedSticker({ entryId: item.entryId, lookId });
    if (!isRoomOpen) return;
    if (e.button !== 0 && e.pointerType === 'mouse') return;

    let startCanvasX: number;
    let startCanvasY: number;
    if (lookId) {
      const slot = defaultFrameSlotFor(item.category);
      const nx = item.posX ?? slot.posX;
      const ny = item.posY ?? slot.posY;
      startCanvasX = originX + nx * FRAME_WIDTH;
      startCanvasY = originY + FRAME_HEADER_HEIGHT + ny * FRAME_BODY_HEIGHT;
    } else {
      startCanvasX = item.posX ?? 240;
      startCanvasY = item.posY ?? 560;
    }

    stickerDragRef.current = {
      entryId: item.entryId,
      fromLookId: lookId,
      pointerId: e.pointerId,
      startClientX: e.clientX,
      startClientY: e.clientY,
      startCanvasX,
      startCanvasY,
      currentCanvasX: startCanvasX,
      currentCanvasY: startCanvasY,
      moved: false,
    };
    e.currentTarget.setPointerCapture(e.pointerId);
  };

  const handleStickerPointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const drag = stickerDragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    const rawDx = e.clientX - drag.startClientX;
    const rawDy = e.clientY - drag.startClientY;
    if (!drag.moved && Math.hypot(rawDx, rawDy) < DRAG_THRESHOLD_PX) return;
    drag.moved = true;

    const scale = transformRef.current.scale;
    const nextX = clampNumber(drag.startCanvasX + rawDx / scale, 40, MOODBOARD_WIDTH - 40);
    const nextY = clampNumber(drag.startCanvasY + rawDy / scale, 40, MOODBOARD_HEIGHT - 40);
    drag.currentCanvasX = nextX;
    drag.currentCanvasY = nextY;

    const key = `${drag.fromLookId ?? 'scratch'}:${drag.entryId}`;
    const el = stickerElRefs.current[key];
    if (el) {
      const dx = nextX - drag.startCanvasX;
      const dy = nextY - drag.startCanvasY;
      el.style.translate = `${dx}px ${dy}px`;
      el.style.zIndex = '99';
    }

    const hit = hitTestFrameBody(nextX, nextY);
    if (hit !== hoveredLookId) {
      setHoveredLookId(hit);
    }
  };

  const handleStickerPointerUp = (e: ReactPointerEvent<HTMLDivElement>) => {
    const drag = stickerDragRef.current;
    if (!drag || drag.pointerId !== e.pointerId) return;
    stickerDragRef.current = null;
    setHoveredLookId(null);
    if (e.currentTarget.hasPointerCapture(e.pointerId)) {
      e.currentTarget.releasePointerCapture(e.pointerId);
    }

    const key = `${drag.fromLookId ?? 'scratch'}:${drag.entryId}`;
    const el = stickerElRefs.current[key];
    if (el) {
      el.style.translate = '';
      el.style.zIndex = '';
    }

    if (!drag.moved) return;

    const targetLookId = hitTestFrameBody(drag.currentCanvasX, drag.currentCanvasY);
    if (targetLookId) {
      const targetIdx = looks.findIndex((l) => l.id === targetLookId);
      const targetOrigin = frameOriginOf(looks[targetIdx], targetIdx);
      const normX = clampNumber((drag.currentCanvasX - targetOrigin.x) / FRAME_WIDTH, 0.08, 0.92);
      const normY = clampNumber(
        (drag.currentCanvasY - (targetOrigin.y + FRAME_HEADER_HEIGHT)) / FRAME_BODY_HEIGHT,
        0.08,
        0.92,
      );
      onMoveStickerAcross({
        entryId: drag.entryId,
        fromLookId: drag.fromLookId,
        toLookId: targetLookId,
        destX: normX,
        destY: normY,
      });
    } else {
      onMoveStickerAcross({
        entryId: drag.entryId,
        fromLookId: drag.fromLookId,
        toLookId: null,
        destX: clampNumber(drag.currentCanvasX, 40, MOODBOARD_WIDTH - 80),
        destY: clampNumber(drag.currentCanvasY, 40, MOODBOARD_HEIGHT - 80),
      });
    }
  };

  // HTML5 Drag & Drop from Left Garment Panel onto Moodboard
  const handleCanvasDragOver = (e: DragEvent<HTMLDivElement>) => {
    if (!isRoomOpen) return;
    if (!e.dataTransfer.types.includes('application/x-closetmind-garment')) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = 'copy';
    const scene = clientToScene(e.clientX, e.clientY);
    const hit = hitTestFrameBody(scene.x, scene.y);
    if (hit !== hoveredLookId) {
      setHoveredLookId(hit);
    }
  };

  const handleCanvasDrop = (e: DragEvent<HTMLDivElement>) => {
    setHoveredLookId(null);
    if (!isRoomOpen) return;
    const raw = e.dataTransfer.getData('application/x-closetmind-garment');
    if (!raw) return;
    e.preventDefault();

    try {
      const payload = JSON.parse(raw) as CanvasDropPayload;
      const scene = clientToScene(e.clientX, e.clientY);
      const hitLookId = hitTestFrameBody(scene.x, scene.y);
      if (hitLookId) {
        const idx = looks.findIndex((l) => l.id === hitLookId);
        const origin = frameOriginOf(looks[idx], idx);
        const nx = clampNumber((scene.x - origin.x) / FRAME_WIDTH, 0.1, 0.9);
        const ny = clampNumber(
          (scene.y - (origin.y + FRAME_HEADER_HEIGHT)) / FRAME_BODY_HEIGHT,
          0.1,
          0.9,
        );
        onDropExternalItem(payload, hitLookId, nx, ny);
      } else {
        onDropExternalItem(
          payload,
          null,
          clampNumber(scene.x, 60, MOODBOARD_WIDTH - 100),
          clampNumber(scene.y, 60, MOODBOARD_HEIGHT - 100),
        );
      }
    } catch {
      // Ignore malformed drag data
    }
  };

  // Leading look by vote count
  let leadingLookId: string | null = null;
  let bestScore = 0;
  for (const look of looks) {
    const sig = computeLookSignature(look.items);
    const count = votes.filter((v) => v.lookId === look.id && v.boardSignature === sig).length;
    if (count > bestScore) {
      bestScore = count;
      leadingLookId = look.id;
    }
  }

  const memberNameByUid = new Map<string, string>();
  for (const m of members) {
    memberNameByUid.set(m.uid, m.displayName);
  }

  return (
    <div
      ref={viewportRef}
      onWheel={handleWheel}
      onPointerDown={handleViewportPointerDown}
      onPointerMove={handleViewportPointerMove}
      onPointerUp={handleViewportPointerUp}
      onPointerCancel={handleViewportPointerUp}
      onDragOver={handleCanvasDragOver}
      onDragLeave={() => setHoveredLookId(null)}
      onDrop={handleCanvasDrop}
      aria-label="Bảng vẽ phối đồ chung"
      className="relative h-full w-full overflow-hidden bg-alabaster touch-none select-none cursor-grab active:cursor-grabbing"
    >
      {/* 2000x1400 Dot-grid moodboard surface */}
      <div
        ref={surfaceRef}
        className="relative origin-top-left will-change-transform"
        style={{
          width: MOODBOARD_WIDTH,
          height: MOODBOARD_HEIGHT,
          backgroundImage: 'radial-gradient(circle, #bfb4a4 1.5px, transparent 1.5px)',
          backgroundSize: '24px 24px',
        }}
      >
        {/* Outfit Frames */}
        {looks.map((look, index) => {
          const origin = frameOriginOf(look, index);
          const isActive = activeLookId === look.id;
          const isLeading = leadingLookId === look.id;
          const isHovered = hoveredLookId === look.id;
          const sig = computeLookSignature(look.items);
          const lookVotes = votes.filter(
            (v) =>
              (v.lookId === look.id || (v.lookId === '' && look.id === 'look_1')) &&
              v.boardSignature === sig,
          );
          const heartCount = lookVotes.filter((v) => v.reaction === 'heart').length;
          const fireCount = lookVotes.filter((v) => v.reaction === 'fire').length;
          const myReaction = lookVotes.find((v) => v.uid === currentUserUid)?.reaction ?? null;
          const commentCount = commentCountsByLook[look.id] ?? 0;

          const wingResults = getLookTryOnResults(look, room.tryOnCache);
          const hasWing = wingResults.length > 0;
          const isWingOpen = hasWing && !collapsedWings[look.id];
          const canDeleteFrame =
            isRoomOpen && looks.length > 1 && (isHost || look.authorUid === currentUserUid);
          const hasTryOnGarment = look.items.some((item) => isTryOnClothingSupported(item));

          return (
            <div
              key={look.id}
              ref={(node) => {
                frameElRefs.current[look.id] = node;
              }}
              style={{
                zIndex: isActive ? 30 : 10,
                transform: `translate3d(${origin.x}px, ${origin.y}px, 0)`,
              }}
              className="absolute left-0 top-0 flex items-start gap-2.5"
            >
              {/* Primary Outfit Board Frame */}
              <div
                data-look-id={look.id}
                style={{ width: FRAME_WIDTH }}
                onPointerDown={(e) => {
                  e.stopPropagation();
                  onSelectLook(look.id);
                }}
                className={`flex shrink-0 flex-col overflow-hidden rounded-3xl bg-surface transition-shadow ${
                  isHovered
                    ? 'border-2 border-terra ring-2 ring-terra/30 shadow-lg'
                    : isActive
                      ? 'border-2 border-espresso ring-2 ring-espresso/15 shadow-lg'
                      : 'border border-sand shadow-md hover:border-umber/60'
                }`}
              >
                {/* Frame Header (Drag handle) */}
                <div
                  onPointerDown={(e) => handleFrameHeaderPointerDown(e, look, index)}
                  onPointerMove={handleFrameHeaderPointerMove}
                  onPointerUp={handleFrameHeaderPointerUp}
                  onPointerCancel={handleFrameHeaderPointerUp}
                  style={{ height: FRAME_HEADER_HEIGHT }}
                  className="flex items-center justify-between gap-2 border-b border-sand bg-stone px-3 cursor-move"
                >
                  <div className="flex min-w-0 items-center gap-1.5">
                    <Move className="h-3.5 w-3.5 shrink-0 text-umber" aria-hidden="true" />
                    <span className="truncate font-serif text-[15px] font-semibold text-ink">
                      {look.title}
                    </span>
                    {isLeading && (
                      <span className="inline-flex shrink-0 items-center gap-1 rounded-full bg-terra-wash px-2 py-0.5 text-xs font-semibold text-terra-ink">
                        <Crown className="h-3 w-3" aria-hidden="true" />
                        Dẫn đầu
                      </span>
                    )}
                  </div>

                  <div
                    className="flex shrink-0 items-center gap-1"
                    onPointerDown={(e) => e.stopPropagation()}
                  >
                    {hasWing && (
                      <button
                        type="button"
                        onClick={() => {
                          onSelectLook(look.id);
                          setCollapsedWings((prev) => ({
                            ...prev,
                            [look.id]: !prev[look.id],
                          }));
                        }}
                        aria-expanded={isWingOpen}
                        className={`inline-flex min-h-[32px] items-center gap-1 rounded-full border px-2.5 text-xs font-semibold transition-colors cursor-pointer ${
                          isWingOpen
                            ? 'border-terra/35 bg-terra-wash text-terra-ink'
                            : 'border-sand bg-surface text-ink hover:bg-stone'
                        }`}
                      >
                        <Sparkles className="h-3 w-3 shrink-0" aria-hidden="true" />
                        <span>Ảnh AI ({wingResults.length})</span>
                      </button>
                    )}
                    {canDeleteFrame && (
                      <button
                        type="button"
                        onClick={() => onDeleteLook(look.id)}
                        aria-label={`Xóa ${look.title}`}
                        className="flex h-8 w-8 items-center justify-center rounded-full text-umber transition-colors hover:bg-danger-bg hover:text-danger cursor-pointer"
                      >
                        <Trash2 className="h-3.5 w-3.5" aria-hidden="true" />
                      </button>
                    )}
                  </div>
                </div>

                {/* Frame Body (Always shows collaborative outfit board) */}
                <div
                  style={{ height: FRAME_BODY_HEIGHT }}
                  className="relative overflow-hidden bg-alabaster"
                >
                  {look.items.length === 0 ? (
                    <div className="flex h-full flex-col items-center justify-center px-6 text-center">
                      <Shirt className="mb-2 h-7 w-7 text-umber" aria-hidden="true" />
                      <p className="m-0 text-sm font-medium text-umber">
                        Chạm món đồ ở khay bên trái hoặc kéo thả vào đây để ghép {look.title}.
                      </p>
                    </div>
                  ) : (
                    look.items.map((item, idx) => {
                      const slot = defaultFrameSlotFor(item.category, look.items);
                      const nx = item.posX ?? slot.posX;
                      const ny = item.posY ?? slot.posY;
                      const scale = item.scale ?? slot.scale;
                      const zIndex = item.zIndex ?? slot.zIndex ?? idx + 1;
                      const imgUrl = resolveSnapshotImageUrl(item);
                      const isSelected =
                        selectedSticker?.entryId === item.entryId &&
                        selectedSticker?.lookId === look.id;

                      return (
                        <div
                          key={item.entryId}
                          ref={(node) => {
                            stickerElRefs.current[`${look.id}:${item.entryId}`] = node;
                          }}
                          onPointerDown={(e) =>
                            handleStickerPointerDown(e, item, look.id, origin.x, origin.y)
                          }
                          onPointerMove={handleStickerPointerMove}
                          onPointerUp={handleStickerPointerUp}
                          onPointerCancel={handleStickerPointerUp}
                          style={{
                            left: `${nx * 100}%`,
                            top: `${ny * 100}%`,
                            zIndex: isSelected ? 40 : zIndex,
                            transform: `translate(-50%, -50%) scale(${scale})`,
                          }}
                          className={`absolute flex w-[112px] flex-col items-center rounded-2xl p-1 cursor-grab active:cursor-grabbing ${
                            isSelected
                              ? 'border-2 border-dashed border-terra bg-surface shadow-md'
                              : 'border border-sand bg-surface/95 shadow-2xs hover:border-terra/60'
                          }`}
                        >
                          <div className="h-[104px] w-[96px] overflow-hidden rounded-xl bg-stone">
                            {imgUrl ? (
                              <img
                                src={imgUrl}
                                alt={item.name}
                                draggable={false}
                                className="h-full w-full object-contain"
                              />
                            ) : (
                              <div className="flex h-full w-full items-center justify-center text-umber">
                                <Shirt className="h-6 w-6" aria-hidden="true" />
                              </div>
                            )}
                          </div>
                          <span className="mt-1 w-full truncate text-center text-xs font-semibold text-ink">
                            {item.name}
                          </span>
                        </div>
                      );
                    })
                  )}
                </div>

                {/* Frame Footer */}
                <div
                  style={{ height: FRAME_FOOTER_HEIGHT }}
                  onPointerDown={(e) => e.stopPropagation()}
                  className="flex items-center justify-between gap-1 border-t border-sand bg-surface px-2"
                >
                  <div className="flex items-center gap-0.5">
                    <BurstReactionButton
                      active={myReaction === 'heart'}
                      disabled={!isRoomOpen}
                      onClick={() => onToggleReaction(look.id, 'heart')}
                      ariaLabel={`Thả tim ${look.title}`}
                      ariaPressed={myReaction === 'heart'}
                      className={`inline-flex min-h-[44px] min-w-[44px] items-center justify-center gap-1 rounded-full px-2 text-xs font-medium tabular-nums transition-colors disabled:opacity-50 ${
                        myReaction === 'heart'
                          ? 'bg-danger-bg text-danger'
                          : 'text-umber hover:bg-stone hover:text-ink'
                      }`}
                    >
                      <Heart
                        className={`h-4 w-4 ${myReaction === 'heart' ? 'fill-current' : ''}`}
                        aria-hidden="true"
                      />
                      <span>{heartCount}</span>
                    </BurstReactionButton>

                    <BurstReactionButton
                      active={myReaction === 'fire'}
                      burstColor="brass"
                      disabled={!isRoomOpen}
                      onClick={() => onToggleReaction(look.id, 'fire')}
                      ariaLabel={`Thả lửa ${look.title}`}
                      ariaPressed={myReaction === 'fire'}
                      className={`inline-flex min-h-[44px] min-w-[44px] items-center justify-center gap-1 rounded-full px-2 text-xs font-medium tabular-nums transition-colors disabled:opacity-50 ${
                        myReaction === 'fire'
                          ? 'bg-terra-wash text-terra-ink'
                          : 'text-umber hover:bg-stone hover:text-ink'
                      }`}
                    >
                      <Flame
                        className={`h-4 w-4 ${myReaction === 'fire' ? 'fill-current' : ''}`}
                        aria-hidden="true"
                      />
                      <span>{fireCount}</span>
                    </BurstReactionButton>

                    <button
                      type="button"
                      onClick={() => onOpenCommentsForLook(look)}
                      aria-label={`Góp ý cho ${look.title}`}
                      className="inline-flex min-h-[44px] min-w-[44px] items-center justify-center gap-1 rounded-full px-2 text-xs font-medium text-umber tabular-nums transition-colors hover:bg-stone hover:text-ink cursor-pointer"
                    >
                      <MessageCircle className="h-4 w-4" aria-hidden="true" />
                      <span>{commentCount}</span>
                    </button>
                  </div>

                  <button
                    type="button"
                    disabled={!isRoomOpen || !hasTryOnGarment}
                    onClick={() => {
                      onSelectLook(look.id);
                      onOpenTryOnForLook(look);
                    }}
                    title={
                      hasTryOnGarment
                        ? `Mặc thử AI cho ${look.title}`
                        : 'Cần ít nhất 1 món quần áo (Áo/Quần/Váy) để thử AI'
                    }
                    className="inline-flex min-h-[40px] items-center gap-1 rounded-full bg-espresso px-3 text-xs font-medium text-alabaster transition-colors hover:bg-ink disabled:opacity-55 cursor-pointer"
                  >
                    <Sparkles className="h-3.5 w-3.5 text-terra" aria-hidden="true" />
                    <span>Thử AI</span>
                  </button>
                </div>
              </div>

              {/* Companion AI Projection Wing (appears alongside board, never replaces it) */}
              {isWingOpen && (
                <div
                  data-ai-wing-for={look.id}
                  onPointerDown={(e) => {
                    e.stopPropagation();
                    onSelectLook(look.id);
                  }}
                  style={{
                    height: FRAME_TOTAL_HEIGHT,
                    width:
                      wingResults.length === 1
                        ? AI_WING_SINGLE_WIDTH
                        : Math.min(2, wingResults.length) * AI_WING_CARD_WIDTH + 28,
                  }}
                  className="flex shrink-0 flex-col overflow-hidden rounded-3xl border border-terra/55 bg-surface shadow-lg"
                >
                  <div
                    style={{ height: FRAME_HEADER_HEIGHT }}
                    className="flex items-center justify-between gap-2 border-b border-sand bg-terra-wash px-3"
                  >
                    <div className="flex min-w-0 items-center gap-1.5">
                      <Sparkles className="h-3.5 w-3.5 shrink-0 text-terra-ink" aria-hidden="true" />
                      <span className="truncate text-xs font-semibold text-ink">
                        Ảnh thử AI · {look.title}
                      </span>
                      {wingResults.length >= 2 && (
                        <span className="shrink-0 rounded-full bg-surface px-2 py-0.5 text-xs font-semibold text-terra-ink tabular-nums">
                          {wingResults.length} ảnh
                        </span>
                      )}
                    </div>

                    <button
                      type="button"
                      onClick={() =>
                        setCollapsedWings((prev) => ({
                          ...prev,
                          [look.id]: true,
                        }))
                      }
                      aria-label={`Thu gọn khung ảnh AI ${look.title}`}
                      className="inline-flex min-h-[32px] shrink-0 items-center gap-0.5 rounded-full border border-sand bg-surface px-2.5 text-xs font-semibold text-ink transition-colors hover:bg-stone cursor-pointer"
                    >
                      <span>Thu gọn</span>
                      <ChevronRight className="h-3.5 w-3.5" aria-hidden="true" />
                    </button>
                  </div>

                  <div
                    onWheel={(e) => e.stopPropagation()}
                    className="flex flex-1 gap-2.5 overflow-x-auto bg-alabaster/60 p-2.5"
                  >
                    {wingResults.map((result) => {
                      const creatorName =
                        memberNameByUid.get(result.createdByUid) ??
                        (result.createdByUid === room.hostUid ? room.hostName : 'Thành viên');
                      const canClearThis =
                        isRoomOpen && (isHost || result.createdByUid === currentUserUid);

                      return (
                        <div
                          key={result.cacheKey}
                          style={{
                            width:
                              wingResults.length === 1
                                ? AI_WING_SINGLE_WIDTH - 22
                                : AI_WING_CARD_WIDTH - 8,
                          }}
                          className="relative h-full shrink-0 overflow-hidden rounded-2xl border border-sand bg-stone"
                        >
                          <button
                            type="button"
                            onClick={() =>
                              setLightboxEntry({
                                lookTitle: look.title,
                                result,
                                creatorName,
                              })
                            }
                            aria-label={`Phóng to ảnh AI của ${creatorName}`}
                            className="block h-full w-full cursor-zoom-in border-0 bg-transparent p-0"
                          >
                            <img
                              src={result.resultImageUrl}
                              alt={`Ảnh mặc thử AI do ${creatorName} thử cho ${look.title}`}
                              draggable={false}
                              className="h-full w-full object-cover object-top"
                            />
                          </button>

                          <div className="pointer-events-none absolute inset-x-0 bottom-0 h-20 bg-gradient-to-t from-ink/65 to-transparent" />
                          <div className="absolute inset-x-2 bottom-2 flex items-center justify-between gap-1.5">
                            <span className="truncate rounded-full bg-surface/95 px-2.5 py-1 text-xs font-semibold text-ink shadow-xs">
                              Do {creatorName} thử
                            </span>
                            {canClearThis && (
                              <button
                                type="button"
                                onClick={() => onClearLookTryOn(look, result)}
                                aria-label={`Gỡ ảnh của ${creatorName}`}
                                className="inline-flex min-h-[32px] shrink-0 items-center gap-1 rounded-full bg-surface/95 px-2.5 py-1 text-xs font-semibold text-danger shadow-xs hover:bg-danger-bg cursor-pointer"
                              >
                                <X className="h-3 w-3" aria-hidden="true" />
                                <span>Gỡ ảnh</span>
                              </button>
                            )}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </div>
              )}
            </div>
          );
        })}

        {/* Scratchpad Stickers (outside Frames) */}
        {room.boardItems.map((item, idx) => {
          const posX = item.posX ?? 220 + idx * 48;
          const posY = item.posY ?? 600;
          const scale = item.scale ?? 1;
          const zIndex = item.zIndex ?? idx + 1;
          const imgUrl = resolveSnapshotImageUrl(item);
          const isSelected =
            selectedSticker?.entryId === item.entryId && selectedSticker?.lookId === null;

          return (
            <div
              key={item.entryId}
              ref={(node) => {
                stickerElRefs.current[`scratch:${item.entryId}`] = node;
              }}
              onPointerDown={(e) => handleStickerPointerDown(e, item, null, 0, 0)}
              onPointerMove={handleStickerPointerMove}
              onPointerUp={handleStickerPointerUp}
              onPointerCancel={handleStickerPointerUp}
              style={{
                left: posX,
                top: posY,
                zIndex: isSelected ? 45 : zIndex,
                transform: `translate(-50%, -50%) scale(${scale})`,
              }}
              className={`absolute flex w-[116px] flex-col items-center rounded-2xl p-1.5 shadow-sm cursor-grab active:cursor-grabbing ${
                isSelected
                  ? 'border-2 border-dashed border-terra bg-surface shadow-md'
                  : 'border border-sand bg-surface hover:border-terra/60'
              }`}
            >
              <div className="h-[100px] w-[96px] overflow-hidden rounded-xl bg-stone">
                {imgUrl ? (
                  <img
                    src={imgUrl}
                    alt={item.name}
                    draggable={false}
                    className="h-full w-full object-contain"
                  />
                ) : (
                  <div className="flex h-full w-full items-center justify-center text-umber">
                    <Shirt className="h-6 w-6" aria-hidden="true" />
                  </div>
                )}
              </div>
              <span className="mt-1 w-full truncate text-center text-xs font-semibold text-ink">
                {item.name}
              </span>
              <span className="text-[11px] font-medium text-terra-ink">Đồ để tạm</span>
            </div>
          );
        })}
      </div>

      {/* Selected Sticker Mini-Bar */}
      {selectedSticker && isRoomOpen && (
        <div
          onPointerDown={(e) => e.stopPropagation()}
          className="absolute left-1/2 top-3 z-30 flex -translate-x-1/2 items-center gap-1 rounded-full border border-sand bg-surface/95 px-2 py-1 shadow-md backdrop-blur-sm"
        >
          <button
            type="button"
            onClick={() => {
              const target =
                selectedSticker.lookId != null
                  ? looks
                      .find((l) => l.id === selectedSticker.lookId)
                      ?.items.find((i) => i.entryId === selectedSticker.entryId)
                  : room.boardItems.find((i) => i.entryId === selectedSticker.entryId);
              const cur = target?.scale ?? 1;
              onUpdateStickerScale(
                selectedSticker.lookId,
                selectedSticker.entryId,
                clampNumber(cur - 0.15, 0.45, 1.85),
              );
            }}
            aria-label="Thu nhỏ món đồ"
            className="flex h-11 w-11 items-center justify-center rounded-full text-ink hover:bg-stone cursor-pointer"
          >
            <Minus className="h-4 w-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => {
              const target =
                selectedSticker.lookId != null
                  ? looks
                      .find((l) => l.id === selectedSticker.lookId)
                      ?.items.find((i) => i.entryId === selectedSticker.entryId)
                  : room.boardItems.find((i) => i.entryId === selectedSticker.entryId);
              const cur = target?.scale ?? 1;
              onUpdateStickerScale(
                selectedSticker.lookId,
                selectedSticker.entryId,
                clampNumber(cur + 0.15, 0.45, 1.85),
              );
            }}
            aria-label="Phóng to món đồ"
            className="flex h-11 w-11 items-center justify-center rounded-full text-ink hover:bg-stone cursor-pointer"
          >
            <Plus className="h-4 w-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() =>
              onBringStickerToFront(selectedSticker.lookId, selectedSticker.entryId)
            }
            aria-label="Đưa lên lớp trên"
            className="flex h-11 w-11 items-center justify-center rounded-full text-ink hover:bg-stone cursor-pointer"
          >
            <ArrowUpToLine className="h-4 w-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => {
              onRemoveSticker(selectedSticker.lookId, selectedSticker.entryId);
              setSelectedSticker(null);
            }}
            aria-label="Gỡ món đồ"
            className="flex h-11 w-11 items-center justify-center rounded-full text-danger hover:bg-danger-bg cursor-pointer"
          >
            <Trash2 className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      )}

      {/* Floating Bottom Moodboard Toolbar */}
      <div
        onPointerDown={(e) => e.stopPropagation()}
        className="absolute bottom-3 left-1/2 z-20 flex max-w-[calc(100%-16px)] -translate-x-1/2 items-center gap-1 rounded-full border border-sand bg-surface/95 p-1.5 shadow-lg backdrop-blur-md"
      >
        <button
          type="button"
          onClick={onToggleDock}
          aria-pressed={isDockOpen}
          className={`inline-flex min-h-[44px] items-center gap-1.5 whitespace-nowrap rounded-full px-3 text-xs font-semibold transition-colors cursor-pointer sm:px-3.5 ${
            isDockOpen ? 'bg-espresso text-alabaster' : 'text-ink hover:bg-stone'
          }`}
        >
          <PanelLeft className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Khay đồ</span>
        </button>

        <button
          type="button"
          disabled={!isRoomOpen || looks.length >= MAX_LOOKS}
          onClick={onCreateLook}
          className="inline-flex min-h-[44px] items-center gap-1 whitespace-nowrap rounded-full bg-terra-wash px-3 text-xs font-semibold text-terra-ink transition-colors hover:bg-terra/20 disabled:opacity-55 cursor-pointer sm:px-3.5"
        >
          <Plus className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Thêm bộ</span>
        </button>

        <button
          type="button"
          onClick={onOpenCommentsDrawer}
          aria-label="Mở khung góp ý phòng"
          className="inline-flex min-h-[44px] items-center gap-1 whitespace-nowrap rounded-full px-3 text-xs font-semibold text-ink transition-colors hover:bg-stone cursor-pointer md:hidden"
        >
          <MessageCircle className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span>Góp ý</span>
        </button>

        <button
          type="button"
          onClick={fitAllFrames}
          aria-label="Thu vừa toàn bộ khung"
          title="Thu vừa toàn bộ khung"
          className="flex min-h-[44px] min-w-[44px] items-center justify-center rounded-full text-ink transition-colors hover:bg-stone cursor-pointer"
        >
          <Maximize2 className="h-4 w-4" aria-hidden="true" />
        </button>

        <div className="hidden items-center gap-0.5 border-l border-sand pl-1 sm:flex">
          <button
            type="button"
            onClick={() => zoomAtCenter(transformRef.current.scale - 0.15)}
            aria-label="Thu nhỏ bảng vẽ"
            className="flex h-10 w-10 items-center justify-center rounded-full text-umber hover:bg-stone hover:text-ink cursor-pointer"
          >
            <Minus className="h-4 w-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => applyTransform(INITIAL_OFFSET_X, INITIAL_OFFSET_Y, 1)}
            aria-label="Đặt lại độ phóng 100%"
            className="min-h-[40px] rounded-full px-2 text-xs font-medium text-ink tabular-nums hover:bg-stone cursor-pointer"
          >
            {zoomPct}%
          </button>
          <button
            type="button"
            onClick={() => zoomAtCenter(transformRef.current.scale + 0.15)}
            aria-label="Phóng to bảng vẽ"
            className="flex h-10 w-10 items-center justify-center rounded-full text-umber hover:bg-stone hover:text-ink cursor-pointer"
          >
            <Plus className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Lightbox for zoomed AI Try-On photo */}
      <AtelierModalBackdrop
        open={Boolean(lightboxEntry)}
        onClose={() => setLightboxEntry(null)}
        ariaLabel={lightboxEntry ? `Xem lớn ảnh AI ${lightboxEntry.lookTitle}` : 'Xem lớn ảnh AI'}
        panelClassName="relative z-10 flex max-h-[90vh] w-full max-w-[460px] flex-col overflow-hidden rounded-3xl border border-sand bg-surface shadow-2xl"
      >
        {lightboxEntry && (
          <div onPointerDown={(e) => e.stopPropagation()} className="flex flex-col">
            <div className="flex items-center justify-between gap-3 border-b border-sand px-4 py-3">
              <div className="min-w-0">
                <p className="m-0 truncate font-serif text-base font-semibold text-ink">
                  {lightboxEntry.lookTitle}
                </p>
                <p className="m-0 text-xs text-umber">Do {lightboxEntry.creatorName} thử</p>
              </div>
              <button
                type="button"
                onClick={() => setLightboxEntry(null)}
                aria-label="Đóng ảnh phóng to"
                className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-alabaster text-ink hover:bg-stone cursor-pointer"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>
            <div className="aspect-[3/4] w-full overflow-hidden bg-stone">
              <img
                src={lightboxEntry.result.resultImageUrl}
                alt={`Ảnh mặc thử AI do ${lightboxEntry.creatorName} thử`}
                className="h-full w-full object-cover object-top"
              />
            </div>
          </div>
        )}
      </AtelierModalBackdrop>
    </div>
  );
}
