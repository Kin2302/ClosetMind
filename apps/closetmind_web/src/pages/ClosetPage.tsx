import { useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import {
  AtelierModalBackdrop,
  AtelierScanBeam,
  BurstReactionButton,
  CollapsiblePanel,
  Magnetic,
  ShimmerCta,
  TiltSpotlightCard,
} from '../components/motion/AtelierMotion';
import {
  Check,
  Heart,
  LayoutGrid,
  Loader2,
  Plus,
  Search,
  Shirt,
  Sparkles,
  Trash2,
  X,
} from 'lucide-react';
import { getGreetingName, useAuth } from '../auth/AuthContext';
import {
  buildSampleGarments,
  detectLoadedSamplePack,
  SAMPLE_PACK_OPTIONS,
  type GarmentItem,
  type SampleWardrobePack,
} from '../data/sampleGarments';
import { ALL_CATEGORY, FILTER_CATEGORIES, categoryLabel } from '../data/wardrobeCatalog';
import {
  clearSampleGarments,
  createGarment,
  deleteGarment,
  filterGarments,
  markGarmentWornToday,
  resolveGarmentImageUrl,
  seedSampleGarments,
  toggleGarmentFavorite,
  updateGarment,
  watchGarments,
} from '../data/wardrobeRepo';
import { isEmbeddableCategory } from '../data/fashionAiModels';
import {
  cancelPendingGarmentEmbed,
  shouldReembedGarment,
  triggerBackgroundGarmentEmbed,
} from '../lib/garmentEmbedService';
import { ClosetRackStage } from '../components/app/ClosetRackStage';
import { GarmentDetailDrawer } from '../components/app/GarmentDetailDrawer';
import {
  GarmentEditorDrawer,
  type GarmentEditorSubmitPayload,
} from '../components/app/GarmentEditorDrawer';
import {
  deleteGarmentMedia,
  recognizeGarmentImage,
  uploadGarmentImageToCloudinary,
  type GarmentRecognitionResult,
} from '../lib/garmentMediaService';
import type { PreparedImage } from '../lib/imagePrepare';
import { writeTryOnHandoffIds } from '../data/tryOnModels';

export interface ClosetPagePreviewProps {
  initialItems?: GarmentItem[];
  greetingNameOverride?: string;
}

function GarmentCard({
  item,
  index,
  onSelect,
  onToggleFavorite,
  favoriteBusy,
  prefersReduced,
}: {
  item: GarmentItem;
  index: number;
  onSelect: (g: GarmentItem) => void;
  onToggleFavorite: (g: GarmentItem) => void;
  favoriteBusy: boolean;
  prefersReduced: boolean | null;
}) {
  const [imgError, setImgError] = useState(false);
  const imgUrl = resolveGarmentImageUrl(item);

  return (
    <motion.article
      initial={prefersReduced ? false : { opacity: 0, y: 12 }}
      animate={prefersReduced ? undefined : { opacity: 1, y: 0 }}
      transition={
        prefersReduced
          ? undefined
          : { duration: 0.28, delay: Math.min(index * 0.03, 0.24), ease: [0.22, 1, 0.36, 1] }
      }
      className="group flex flex-col overflow-hidden rounded-2xl border border-sand bg-surface transition-[border-color,box-shadow] duration-150 hover:border-terra/40 hover:shadow-sm"
    >
      <TiltSpotlightCard className="flex flex-1 flex-col">
      <div className="relative aspect-[3/4] w-full overflow-hidden bg-stone">
        <button
          type="button"
          onClick={() => onSelect(item)}
          aria-label={`Xem chi tiết ${item.name}`}
          className="block h-full w-full cursor-pointer border-0 bg-transparent p-0 text-left"
        >
          {imgUrl && !imgError ? (
            <img
              src={imgUrl}
              alt={item.name}
              onError={() => setImgError(true)}
              loading="lazy"
              className="h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
            />
          ) : (
            <div className="flex h-full w-full items-center justify-center text-umber">
              <Shirt className="h-10 w-10" aria-hidden="true" />
            </div>
          )}
        </button>

        {item.isSample && (
          <span className="pointer-events-none absolute left-3 top-3 rounded-full border border-sand bg-surface/95 px-2.5 py-0.5 text-xs font-medium text-ink shadow-2xs">
            Mẫu
          </span>
        )}

        <BurstReactionButton
          active={item.isFavorite}
          onClick={() => onToggleFavorite(item)}
          disabled={favoriteBusy}
          ariaLabel={item.isFavorite ? `Bỏ yêu thích ${item.name}` : `Yêu thích ${item.name}`}
          ariaPressed={item.isFavorite}
          className={`absolute right-3 top-3 z-20 flex h-11 w-11 items-center justify-center rounded-full border transition-colors disabled:opacity-60 ${
            item.isFavorite
              ? 'border-terra/30 bg-terra-wash text-terra-ink'
              : 'border-sand bg-surface/90 text-umber hover:text-ink'
          }`}
        >
          <Heart
            className={`h-4 w-4 ${item.isFavorite ? 'fill-current' : ''}`}
            aria-hidden="true"
          />
        </BurstReactionButton>
      </div>

      <button
        type="button"
        onClick={() => onSelect(item)}
        className="flex flex-1 flex-col justify-between gap-1 border-0 bg-transparent p-4 text-left cursor-pointer"
      >
        <p className="m-0 line-clamp-2 text-[15px] font-medium text-ink">{item.name}</p>
        <p className="m-0 text-xs text-umber tabular-nums">
          {categoryLabel(item.category)} · Mặc {item.wearCount} lần
        </p>
      </button>
      </TiltSpotlightCard>
    </motion.article>
  );
}

export function ClosetPage({ preview }: { preview?: ClosetPagePreviewProps } = {}) {
  const { user } = useAuth();
  const navigate = useNavigate();
  const prefersReduced = useReducedMotion();
  const isPreview = Boolean(preview);

  const [items, setItems] = useState<GarmentItem[]>(() => preview?.initialItems ?? []);
  const [loading, setLoading] = useState(!isPreview);
  const [error, setError] = useState<string | null>(null);
  const [retryTick, setRetryTick] = useState(0);

  const [viewMode, setViewMode] = useState<'rack' | 'catalog'>('rack');
  const [activeRackItemId, setActiveRackItemId] = useState<string | null>(null);
  const [selectedCategory, setSelectedCategory] = useState<string>(ALL_CATEGORY);
  const [favoritesOnly, setFavoritesOnly] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [selectedItemId, setSelectedItemId] = useState<string | null>(null);

  const [mutatingSample, setMutatingSample] = useState(false);
  const [confirmClearSample, setConfirmClearSample] = useState(false);
  const [favoriteBusyIds, setFavoriteBusyIds] = useState<Record<string, boolean>>({});
  const [wornBusy, setWornBusy] = useState(false);
  const [deleteBusy, setDeleteBusy] = useState(false);
  const [drawerError, setDrawerError] = useState<string | null>(null);
  const [statusToast, setStatusToast] = useState<string | null>(null);
  const [editorState, setEditorState] = useState<{
    open: boolean;
    mode: 'create' | 'edit';
    item: GarmentItem | null;
  }>({ open: false, mode: 'create', item: null });

  const searchInputRef = useRef<HTMLInputElement>(null);
  const toastTimerRef = useRef<number | null>(null);
  const previewBlobUrlsRef = useRef<string[]>([]);

  const showToast = (msg: string) => {
    setStatusToast(msg);
    if (toastTimerRef.current != null) {
      window.clearTimeout(toastTimerRef.current);
    }
    toastTimerRef.current = window.setTimeout(() => {
      setStatusToast(null);
      toastTimerRef.current = null;
    }, 3200);
  };

  useEffect(() => {
    return () => {
      if (toastTimerRef.current != null) {
        window.clearTimeout(toastTimerRef.current);
      }
      for (const url of previewBlobUrlsRef.current) {
        URL.revokeObjectURL(url);
      }
      previewBlobUrlsRef.current = [];
    };
  }, []);

  useEffect(() => {
    if (isPreview) {
      setItems(preview?.initialItems ?? []);
      setLoading(false);
      return;
    }
    if (!user) return;
    setLoading(true);
    setError(null);
    const unsubscribe = watchGarments(
      user.uid,
      (nextItems) => {
        setItems(nextItems);
        setLoading(false);
      },
      (err) => {
        setError(err.message || 'Không thể tải dữ liệu tủ đồ lúc này.');
        setLoading(false);
      },
    );
    return unsubscribe;
  }, [isPreview, preview?.initialItems, user, retryTick]);

  useEffect(() => {
    if (searchOpen) {
      searchInputRef.current?.focus();
    }
  }, [searchOpen]);

  const selectedItem = useMemo(
    () => (selectedItemId ? items.find((g) => g.id === selectedItemId) ?? null : null),
    [items, selectedItemId],
  );

  const categoryCounts = useMemo(() => {
    const counts: Record<string, number> = { [ALL_CATEGORY]: items.length };
    for (const item of items) {
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    return counts;
  }, [items]);

  const favoriteCount = useMemo(
    () => items.filter((item) => item.isFavorite).length,
    [items],
  );

  const filteredItems = useMemo(() => {
    const base = filterGarments(items, selectedCategory, searchQuery);
    return favoritesOnly ? base.filter((item) => item.isFavorite) : base;
  }, [items, selectedCategory, searchQuery, favoritesOnly]);

  const effectiveRackItemId = useMemo(() => {
    if (filteredItems.length === 0) return null;
    return filteredItems.some((g) => g.id === activeRackItemId)
      ? activeRackItemId
      : filteredItems[0].id;
  }, [filteredItems, activeRackItemId]);

  const hasSampleItems = useMemo(() => items.some((g) => g.isSample), [items]);
  const loadedSamplePack = useMemo(() => detectLoadedSamplePack(items), [items]);
  const [samplePickerOpen, setSamplePickerOpen] = useState(false);
  const greetingName = preview?.greetingNameOverride ?? getGreetingName(user);

  const handleSeedSamples = async (pack: SampleWardrobePack = 'women') => {
    if (mutatingSample) return;
    const packMeta = SAMPLE_PACK_OPTIONS.find((p) => p.id === pack);
    if (isPreview) {
      setItems((prev) => {
        const userOnly = prev.filter((g) => !g.isSample);
        const nextSamples = buildSampleGarments(pack);
        return [...userOnly, ...nextSamples];
      });
      setActiveRackItemId(null);
      setSamplePickerOpen(false);
      setConfirmClearSample(false);
      showToast(`Đã nạp bộ ${packMeta?.label ?? 'tủ đồ mẫu'} (${packMeta?.count ?? ''} món)`);
      return;
    }
    if (!user) return;
    setError(null);
    setMutatingSample(true);
    try {
      await seedSampleGarments(user.uid, pack);
      setActiveRackItemId(null);
      setSamplePickerOpen(false);
      setConfirmClearSample(false);
      showToast(`Đã nạp bộ ${packMeta?.label ?? 'tủ đồ mẫu'}`);
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : 'Không thể nạp tủ đồ mẫu lúc này. Vui lòng thử lại.',
      );
    } finally {
      setMutatingSample(false);
    }
  };

  const handleClearSamples = async () => {
    if (mutatingSample) return;
    if (isPreview) {
      setItems((prev) => prev.filter((g) => !g.isSample));
      setConfirmClearSample(false);
      setSamplePickerOpen(false);
      showToast('Đã xóa toàn bộ đồ mẫu');
      return;
    }
    if (!user) return;
    setError(null);
    setMutatingSample(true);
    try {
      await clearSampleGarments(user.uid);
      setConfirmClearSample(false);
      setSamplePickerOpen(false);
      showToast('Đã xóa toàn bộ đồ mẫu');
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : 'Không thể xóa đồ mẫu lúc này. Vui lòng thử lại.',
      );
    } finally {
      setMutatingSample(false);
    }
  };

  const handleToggleFavorite = async (item: GarmentItem) => {
    if (favoriteBusyIds[item.id]) return;
    if (isPreview) {
      setItems((prev) =>
        prev.map((g) => (g.id === item.id ? { ...g, isFavorite: !g.isFavorite } : g)),
      );
      return;
    }
    if (!user) return;
    setDrawerError(null);
    setError(null);
    setFavoriteBusyIds((prev) => ({ ...prev, [item.id]: true }));
    try {
      await toggleGarmentFavorite(user.uid, item.id, !item.isFavorite);
    } catch (err) {
      const msg =
        err instanceof Error ? err.message : 'Không thể cập nhật trạng thái yêu thích.';
      setDrawerError(msg);
      setError(msg);
    } finally {
      setFavoriteBusyIds((prev) => {
        const next = { ...prev };
        delete next[item.id];
        return next;
      });
    }
  };

  const handleMarkWorn = async (item: GarmentItem) => {
    if (wornBusy) return;
    if (isPreview) {
      const now = new Date();
      setItems((prev) =>
        prev.map((g) =>
          g.id === item.id ? { ...g, wearCount: g.wearCount + 1, lastWornAt: now } : g,
        ),
      );
      return;
    }
    if (!user) return;
    setDrawerError(null);
    setWornBusy(true);
    try {
      await markGarmentWornToday(user.uid, item.id);
    } catch (err) {
      setDrawerError(
        err instanceof Error ? err.message : 'Không thể ghi nhận lần mặc hôm nay.',
      );
      throw err;
    } finally {
      setWornBusy(false);
    }
  };

  const openCreateDrawer = () => {
    setSelectedItemId(null);
    setDrawerError(null);
    setEditorState({ open: true, mode: 'create', item: null });
  };

  const openEditDrawer = (item: GarmentItem) => {
    setSelectedItemId(null);
    setDrawerError(null);
    setEditorState({ open: true, mode: 'edit', item });
  };

  const handleRecognizeImage = async (
    prepared: PreparedImage,
    signal: AbortSignal,
  ): Promise<GarmentRecognitionResult> => {
    if (isPreview) {
      await new Promise<void>((resolve, reject) => {
        const timer = window.setTimeout(resolve, 250);
        signal.addEventListener(
          'abort',
          () => {
            window.clearTimeout(timer);
            reject(new DOMException('Aborted', 'AbortError'));
          },
          { once: true },
        );
      });
      return {
        imageStatus: 'single',
        name: 'Áo cardigan len kem',
        category: 'outerwear',
        subcategory: 'Áo cardigan',
        colors: ['beige'],
        pattern: 'solid',
        fit: 'relaxed',
        formality: 'smart_casual',
        weatherWeight: 'medium',
        details: ['Cài nút trước'],
        styleTags: ['tối giản', 'hàn quốc'],
        enLabel: 'cream knit cardigan',
        lifeTags: ['easy_layering', 'womenswear'],
      };
    }
    return recognizeGarmentImage(prepared, signal);
  };

  const handleEditorSubmit = async ({
    form,
    newImage,
    hiddenAiMeta,
  }: GarmentEditorSubmitPayload) => {
    if (isPreview) {
      const now = new Date();
      let previewImageUrl: string | null = null;
      if (newImage) {
        previewImageUrl = URL.createObjectURL(newImage.blob);
        previewBlobUrlsRef.current.push(previewImageUrl);
      }

      if (editorState.mode === 'create') {
        const newId = `preview_${Date.now()}`;
        const created: GarmentItem = {
          id: newId,
          name: form.name,
          category: form.category,
          subcategory: form.subcategory,
          colors: form.colors,
          pattern: form.pattern,
          fit: form.fit,
          formality: form.formality,
          weatherWeight: form.weatherWeight,
          details: form.details,
          styleTags: form.styleTags,
          occasions: form.occasions,
          imageUrl: null,
          imagePublicId: null,
          localAssetPath: previewImageUrl ? null : 'assets/sample_garments/top_cream_shirt.jpg',
          isFavorite: false,
          isSample: false,
          wearCount: 0,
          lastWornAt: null,
          price: form.price,
          createdAt: now,
          updatedAt: now,
        };
        if (previewImageUrl) {
          created.imageUrl = previewImageUrl;
        }
        setItems((prev) => [created, ...prev]);
        setSelectedCategory(ALL_CATEGORY);
        setFavoritesOnly(false);
        setSearchQuery('');
        setActiveRackItemId(newId);
        setEditorState({ open: false, mode: 'create', item: null });
        showToast('Đã thêm món vào tủ đồ');
        return;
      }

      const target = editorState.item;
      if (!target) return;
      setItems((prev) =>
        prev.map((g) =>
          g.id === target.id
            ? {
                ...g,
                ...form,
                imageUrl: previewImageUrl ?? g.imageUrl,
                localAssetPath: previewImageUrl ? null : g.localAssetPath,
                updatedAt: now,
              }
            : g,
        ),
      );
      setEditorState({ open: false, mode: 'create', item: null });
      showToast('Đã lưu thay đổi');
      return;
    }

    if (!user) {
      throw new Error('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
    }

    if (editorState.mode === 'create') {
      let uploaded: { secureUrl: string; publicId: string } | null = null;
      if (newImage) {
        uploaded = await uploadGarmentImageToCloudinary(newImage);
      }
      try {
        const newId = await createGarment(user.uid, {
          ...form,
          imageUrl: uploaded?.secureUrl ?? null,
          imagePublicId: uploaded?.publicId ?? null,
          ...(hiddenAiMeta.refreshMetadata
            ? {}
            : {
                enLabel: hiddenAiMeta.enLabel,
                lifeTags: hiddenAiMeta.lifeTags,
              }),
        });
        setSelectedCategory(ALL_CATEGORY);
        setFavoritesOnly(false);
        setSearchQuery('');
        setActiveRackItemId(newId);
        setEditorState({ open: false, mode: 'create', item: null });
        showToast('Đã thêm món vào tủ đồ');
        void triggerBackgroundGarmentEmbed({
          uid: user.uid,
          garmentId: newId,
          isSample: false,
          isPreview: false,
          snapshot: form,
          imageUrl: uploaded?.secureUrl ?? null,
          enLabel: hiddenAiMeta.enLabel,
          lifeTags: hiddenAiMeta.lifeTags,
          refreshMetadata: hiddenAiMeta.refreshMetadata,
        });
      } catch (err) {
        if (uploaded?.publicId) {
          void deleteGarmentMedia(uploaded.publicId).catch(() => undefined);
        }
        throw err;
      }
      return;
    }

    const target = editorState.item;
    if (!target) return;
    let uploaded: { secureUrl: string; publicId: string } | null = null;
    if (newImage) {
      uploaded = await uploadGarmentImageToCloudinary(newImage);
    }

    const replaceImage = Boolean(uploaded);
    const changingToNonEmbeddable = !isEmbeddableCategory(form.category);
    const needsReembed =
      !target.isSample &&
      !changingToNonEmbeddable &&
      shouldReembedGarment(target, form, { replaceImage });

    try {
      await updateGarment(
        user.uid,
        target.id,
        uploaded
          ? {
              ...form,
              imageUrl: uploaded.secureUrl,
              imagePublicId: uploaded.publicId,
              ...(hiddenAiMeta.refreshMetadata
                ? {}
                : {
                    enLabel: hiddenAiMeta.enLabel,
                    lifeTags: hiddenAiMeta.lifeTags,
                  }),
            }
          : {
              ...form,
              ...(hiddenAiMeta.refreshMetadata
                ? {}
                : {
                    enLabel: hiddenAiMeta.enLabel,
                    lifeTags: hiddenAiMeta.lifeTags,
                  }),
            },
        {
          replaceImage,
          clearEmbedding: changingToNonEmbeddable,
          updateHiddenMetadata: !changingToNonEmbeddable && needsReembed,
        },
      );

      if (
        uploaded &&
        target.imagePublicId &&
        target.imagePublicId !== uploaded.publicId &&
        !target.isSample
      ) {
        void deleteGarmentMedia(target.imagePublicId).catch(() => undefined);
      }

      setEditorState({ open: false, mode: 'create', item: null });
      showToast('Đã lưu thay đổi');
      if (needsReembed) {
        void triggerBackgroundGarmentEmbed({
          uid: user.uid,
          garmentId: target.id,
          isSample: target.isSample,
          isPreview: false,
          snapshot: form,
          imageUrl: uploaded?.secureUrl ?? target.imageUrl,
          enLabel: hiddenAiMeta.refreshMetadata
            ? null
            : (hiddenAiMeta.enLabel ?? target.enLabel ?? null),
          lifeTags: hiddenAiMeta.refreshMetadata
            ? null
            : hiddenAiMeta.lifeTags.length > 0
              ? hiddenAiMeta.lifeTags
              : (target.lifeTags ?? null),
          refreshMetadata: hiddenAiMeta.refreshMetadata,
        });
      }
    } catch (err) {
      if (uploaded?.publicId) {
        void deleteGarmentMedia(uploaded.publicId).catch(() => undefined);
      }
      throw err;
    }
  };

  const handleDeleteGarment = async (item: GarmentItem) => {
    if (deleteBusy) return;
    if (isPreview) {
      setItems((prev) => prev.filter((g) => g.id !== item.id));
      setSelectedItemId(null);
      showToast('Đã xóa món khỏi tủ đồ');
      return;
    }

    if (!user) return;
    setDrawerError(null);
    setDeleteBusy(true);
    try {
      cancelPendingGarmentEmbed(item.id);
      await deleteGarment(user.uid, item.id);
      setSelectedItemId(null);
      if (item.imagePublicId && !item.isSample) {
        void deleteGarmentMedia(item.imagePublicId).catch(() => undefined);
      }
      showToast('Đã xóa món khỏi tủ đồ');
    } catch (err) {
      setDrawerError(
        err instanceof Error ? err.message : 'Không thể xóa món đồ lúc này.',
      );
    } finally {
      setDeleteBusy(false);
    }
  };

  const resetFilters = () => {
    setSelectedCategory(ALL_CATEGORY);
    setFavoritesOnly(false);
    setSearchQuery('');
    setSearchOpen(false);
  };

  const closeSearch = () => {
    setSearchQuery('');
    setSearchOpen(false);
  };

  return (
    <div className="bg-alabaster">
      {/* Single-Row Editorial Sub-Bar */}
      <div className="border-b border-sand bg-alabaster">
        <div className="mx-auto max-w-[1320px] px-4 sm:px-8">
          <div className="flex min-h-[52px] flex-wrap items-center justify-between gap-2 sm:gap-4">
            {/* Left: Hairline Category Tabs */}
            <div className="relative min-w-0 flex-1">
              <div
                className="no-scrollbar flex items-center gap-0.5 overflow-x-auto pr-6 lg:pr-0"
                role="tablist"
                aria-label="Lọc theo danh mục"
              >
                {FILTER_CATEGORIES.map((cat) => {
                  const active = selectedCategory === cat;
                  const count = categoryCounts[cat] ?? 0;
                  return (
                    <button
                      key={cat}
                      type="button"
                      role="tab"
                      aria-selected={active}
                      onClick={() => setSelectedCategory(cat)}
                      className={`relative min-h-[48px] shrink-0 whitespace-nowrap px-2 text-sm transition-colors cursor-pointer ${
                        active ? 'font-medium text-ink' : 'font-normal text-umber hover:text-ink'
                      }`}
                    >
                      <span>{categoryLabel(cat)}</span>
                      <span
                        className={`ml-1 text-xs tabular-nums ${
                          active ? 'font-semibold text-terra-ink' : 'text-umber'
                        }`}
                      >
                        {count}
                      </span>
                      {active && (
                        <motion.span
                          layoutId={prefersReduced ? undefined : 'closet-cat-underline'}
                          transition={
                            prefersReduced
                              ? { duration: 0 }
                              : { type: 'spring', stiffness: 380, damping: 32 }
                          }
                          aria-hidden="true"
                          className="absolute inset-x-2.5 bottom-0 h-[1.5px] bg-espresso"
                        />
                      )}
                    </button>
                  );
                })}
              </div>
              <span
                aria-hidden="true"
                className="pointer-events-none absolute inset-y-0 right-0 w-8 bg-gradient-to-l from-alabaster to-transparent lg:hidden"
              />
            </div>

            {/* Right: Yêu thích, Search Toggle, Trưng bày | Mục lục, Xóa đồ mẫu, + Thêm món */}
            <div className="flex w-full flex-wrap items-center justify-end gap-2 pb-2 sm:pb-0 lg:w-auto">
              <button
                type="button"
                onClick={() => setFavoritesOnly((prev) => !prev)}
                aria-pressed={favoritesOnly}
                aria-label="Lọc món yêu thích"
                className={`inline-flex min-h-[44px] shrink-0 items-center gap-1.5 rounded-full border px-3 text-sm font-medium tabular-nums transition-colors cursor-pointer ${
                  favoritesOnly
                    ? 'border-terra/35 bg-terra-wash text-terra-ink'
                    : 'border-sand bg-surface text-umber hover:bg-stone hover:text-ink'
                }`}
              >
                <Heart
                  className={`h-4 w-4 ${favoritesOnly ? 'fill-current' : ''}`}
                  aria-hidden="true"
                />
                <span>{favoriteCount}</span>
              </button>
              {!searchOpen ? (
                <button
                  type="button"
                  onClick={() => setSearchOpen(true)}
                  aria-label="Tìm kiếm món đồ"
                  aria-expanded={false}
                  className="relative inline-flex min-h-[44px] min-w-[44px] items-center justify-center rounded-full border border-sand bg-surface text-sm font-medium text-ink transition-colors hover:bg-stone cursor-pointer"
                >
                  <Search className="h-4 w-4" aria-hidden="true" />
                  {searchQuery.trim().length > 0 && (
                    <span
                      aria-hidden="true"
                      className="absolute right-2 top-2 h-2 w-2 rounded-full bg-terra"
                    />
                  )}
                </button>
              ) : (
                <div className="relative flex w-full items-center sm:w-64">
                  <label htmlFor="closet-search-input" className="sr-only">
                    Tìm kiếm món đồ trong tủ
                  </label>
                  <Search
                    className="pointer-events-none absolute left-3.5 h-4 w-4 text-umber"
                    aria-hidden="true"
                  />
                  <input
                    ref={searchInputRef}
                    id="closet-search-input"
                    type="text"
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Escape') {
                        closeSearch();
                      }
                    }}
                    placeholder="Tìm tên, màu sắc…"
                    className="min-h-[44px] w-full rounded-full border border-sand bg-surface pl-10 pr-12 text-base text-ink placeholder:text-umber"
                  />
                  <button
                    type="button"
                    onClick={closeSearch}
                    aria-label="Đóng tìm kiếm"
                    className="absolute right-0 z-10 flex h-11 w-11 items-center justify-center rounded-full text-umber hover:text-ink cursor-pointer"
                  >
                    <X className="h-4 w-4" aria-hidden="true" />
                  </button>
                </div>
              )}

              {/* View Switcher */}
              <div
                role="group"
                aria-label="Chế độ xem tủ đồ"
                className="inline-flex min-h-[44px] items-center rounded-full border border-sand bg-surface p-0.5"
              >
                {(
                  [
                    { id: 'rack', label: 'Trưng bày', icon: Shirt },
                    { id: 'catalog', label: 'Mục lục', icon: LayoutGrid },
                  ] as const
                ).map((opt) => {
                  const active = viewMode === opt.id;
                  const Icon = opt.icon;
                  return (
                    <button
                      key={opt.id}
                      type="button"
                      onClick={() => setViewMode(opt.id)}
                      aria-pressed={active}
                      className={`relative inline-flex min-h-[44px] items-center gap-1.5 rounded-full px-3.5 text-sm font-medium transition-colors cursor-pointer ${
                        active ? 'text-alabaster' : 'text-umber hover:text-ink'
                      }`}
                    >
                      {active && (
                        <motion.span
                          layoutId={prefersReduced ? undefined : 'closet-view-switch'}
                          transition={
                            prefersReduced
                              ? { duration: 0 }
                              : { type: 'spring', stiffness: 360, damping: 32 }
                          }
                          aria-hidden="true"
                          className="absolute inset-0 rounded-full bg-espresso"
                        />
                      )}
                      <Icon className="relative z-10 h-4 w-4" aria-hidden="true" />
                      <span className="relative z-10">{opt.label}</span>
                    </button>
                  );
                })}
              </div>

              <button
                type="button"
                onClick={() => {
                  setConfirmClearSample(false);
                  setSamplePickerOpen(true);
                }}
                aria-label="Chọn bộ tủ đồ mẫu"
                className="btn-secondary !min-h-[44px] !px-3 text-sm shrink-0"
              >
                <Sparkles className="h-4 w-4 text-terra-ink" aria-hidden="true" />
                <span>Đồ mẫu</span>
              </button>

              <Magnetic>
                <ShimmerCta onClick={openCreateDrawer} className="!px-4">
                  <Plus className="h-4 w-4" aria-hidden="true" />
                  <span>Thêm món</span>
                </ShimmerCta>
              </Magnetic>
            </div>
          </div>
        </div>
      </div>

      {/* Main Content Space */}
      <div className="mx-auto max-w-[1320px] px-4 pt-6 sm:px-8 sm:pt-8">
        {/* Error banner */}
        {error && (
          <div
            role="alert"
            className="mb-6 flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-danger/25 bg-danger-bg p-4 text-sm text-danger"
          >
            <span>{error}</span>
            <button
              type="button"
              onClick={() => setRetryTick((t) => t + 1)}
              className="btn-secondary !min-h-[44px] !px-4 text-xs"
            >
              Thử lại
            </button>
          </div>
        )}

        {loading ? (
          <div className="mx-auto flex max-w-md flex-col items-center py-8">
            <h1 className="sr-only">Tủ đồ của {greetingName}</h1>
            <AtelierScanBeam
              variant="card"
              label="Đang sắp xếp sào treo đồ của bạn…"
              className="w-full"
            />
          </div>
        ) : items.length === 0 ? (
          <div className="mx-auto max-w-xl space-y-6 rounded-2xl border border-sand bg-surface p-8 text-center sm:p-12">
            <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-full border border-terra/25 bg-terra-wash text-terra-ink">
              <Sparkles className="h-5 w-5" aria-hidden="true" />
            </div>
            <div className="space-y-2">
              <h1 className="m-0 text-2xl text-ink sm:text-3xl">Tủ đồ của bạn đang trống</h1>
              <p className="mx-auto max-w-md text-sm text-umber">
                Nạp nhanh tủ đồ mẫu Thời trang Nữ hoặc Thời trang Nam để trải nghiệm ngay mọi tính năng, bạn có thể đổi bộ hoặc xóa sạch bất cứ lúc nào.
              </p>
            </div>
            <div className="flex flex-wrap items-center justify-center gap-3">
              <button
                type="button"
                onClick={openCreateDrawer}
                className="btn-primary"
              >
                <Plus className="h-4 w-4" aria-hidden="true" />
                Thêm món đầu tiên
              </button>
              <button
                type="button"
                onClick={() => void handleSeedSamples('women')}
                disabled={mutatingSample}
                className="btn-secondary"
              >
                {mutatingSample ? <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" /> : null}
                Nạp tủ mẫu Nữ (20 món)
              </button>
              <button
                type="button"
                onClick={() => void handleSeedSamples('men')}
                disabled={mutatingSample}
                className="btn-secondary"
              >
                Nạp tủ mẫu Nam (18 món)
              </button>
            </div>
          </div>
        ) : filteredItems.length === 0 ? (
          <div className="mx-auto max-w-lg space-y-4 rounded-2xl border border-sand bg-surface p-8 text-center">
            <h1 className="sr-only">Tủ đồ của {greetingName}</h1>
            <p className="m-0 text-sm text-umber">
              Không tìm thấy món đồ nào khớp với bộ lọc hiện tại.
            </p>
            <button type="button" onClick={resetFilters} className="btn-secondary !px-5 text-sm">
              Xóa bộ lọc
            </button>
          </div>
        ) : (
          <AnimatePresence mode="wait">
            {viewMode === 'rack' ? (
              <motion.div
                key="rack-view"
                initial={prefersReduced ? false : { opacity: 0 }}
                animate={prefersReduced ? undefined : { opacity: 1 }}
                exit={prefersReduced ? undefined : { opacity: 0 }}
                transition={prefersReduced ? { duration: 0 } : { duration: 0.2 }}
              >
                <h1 className="sr-only">Tủ đồ của {greetingName}</h1>
                <ClosetRackStage
                  items={filteredItems}
                  activeId={effectiveRackItemId}
                  onActiveChange={setActiveRackItemId}
                  onOpenDetail={(g) => {
                    setDrawerError(null);
                    setSelectedItemId(g.id);
                  }}
                  onToggleFavorite={handleToggleFavorite}
                  onMarkWorn={handleMarkWorn}
                  favoriteBusyIds={favoriteBusyIds}
                  wornBusy={wornBusy}
                  keyboardEnabled={!selectedItem && !editorState.open && !samplePickerOpen}
                />
              </motion.div>
            ) : (
              <motion.div
                key="catalog-view"
                initial={prefersReduced ? false : { opacity: 0 }}
                animate={prefersReduced ? undefined : { opacity: 1 }}
                exit={prefersReduced ? undefined : { opacity: 0 }}
                transition={prefersReduced ? { duration: 0 } : { duration: 0.2 }}
              >
                <div className="mb-6 flex items-baseline justify-between gap-4">
                  <h1 className="m-0 font-serif text-2xl text-ink sm:text-3xl">
                    Tủ đồ của {greetingName}
                  </h1>
                  <p className="m-0 text-sm text-umber tabular-nums">
                    {filteredItems.length} món
                  </p>
                </div>

                <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 sm:gap-6 lg:grid-cols-4 xl:grid-cols-5">
                  {filteredItems.map((item, idx) => (
                    <GarmentCard
                      key={item.id}
                      item={item}
                      index={idx}
                      onSelect={(g) => {
                        setActiveRackItemId(g.id);
                        setDrawerError(null);
                        setSelectedItemId(g.id);
                      }}
                      onToggleFavorite={(g) => void handleToggleFavorite(g)}
                      favoriteBusy={Boolean(favoriteBusyIds[item.id])}
                      prefersReduced={prefersReduced}
                    />
                  ))}
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        )}
      </div>

      <GarmentDetailDrawer
        item={selectedItem}
        onClose={() => {
          setDrawerError(null);
          setSelectedItemId(null);
        }}
        onToggleFavorite={handleToggleFavorite}
        onMarkWorn={handleMarkWorn}
        onTryOn={(garment) => {
          writeTryOnHandoffIds([garment.id]);
          setSelectedItemId(null);
          navigate(import.meta.env.DEV && isPreview ? '/dev/tryon-preview' : '/app/try-on', {
            state: { tryOnItemIds: [garment.id] },
          });
        }}
        onEdit={openEditDrawer}
        onDelete={handleDeleteGarment}
        mutatingFavorite={selectedItem ? Boolean(favoriteBusyIds[selectedItem.id]) : false}
        mutatingWorn={wornBusy}
        mutatingDelete={deleteBusy}
        actionError={drawerError}
      />

      <GarmentEditorDrawer
        open={editorState.open}
        mode={editorState.mode}
        initialItem={editorState.item}
        onClose={() => setEditorState({ open: false, mode: 'create', item: null })}
        onRecognizeImage={handleRecognizeImage}
        onSubmit={handleEditorSubmit}
      />

      <AtelierModalBackdrop
        open={samplePickerOpen}
        onClose={() => !mutatingSample && setSamplePickerOpen(false)}
        ariaLabel="Chọn bộ tủ đồ mẫu"
        panelClassName="relative z-10 w-full max-w-[520px] rounded-3xl border border-sand bg-alabaster p-6 text-ink shadow-2xl"
      >
        <div className="mb-4 flex items-start justify-between gap-4">
          <div>
            <p className="m-0 text-xs font-semibold uppercase tracking-[0.12em] text-terra-ink">
              Trải nghiệm nhanh
            </p>
            <h2 className="m-0 mt-1 font-serif text-2xl text-ink">Chọn bộ tủ đồ mẫu</h2>
          </div>
          <button
            type="button"
            onClick={() => setSamplePickerOpen(false)}
            disabled={mutatingSample}
            aria-label="Đóng hộp thoại chọn bộ mẫu"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-surface text-ink hover:bg-stone cursor-pointer disabled:opacity-50"
          >
            <X className="h-5 w-5" aria-hidden="true" />
          </button>
        </div>

        <p className="m-0 mb-4 text-sm leading-relaxed text-umber">
          Đổi bộ mẫu chỉ thay thế các món gắn nhãn <strong>Mẫu</strong>, giữ nguyên toàn bộ đồ cá nhân của bạn.
        </p>

        <div className="space-y-2.5">
          {SAMPLE_PACK_OPTIONS.map((pack) => {
            const isCurrent = loadedSamplePack === pack.id;
            return (
              <button
                key={pack.id}
                type="button"
                disabled={mutatingSample}
                onClick={() => void handleSeedSamples(pack.id)}
                className={`flex w-full items-start justify-between gap-3 rounded-2xl border p-4 text-left transition-colors active:scale-[0.99] cursor-pointer disabled:opacity-60 ${
                  isCurrent
                    ? 'border-espresso bg-surface ring-1 ring-espresso shadow-xs'
                    : 'border-sand bg-surface hover:border-terra-ink hover:bg-stone/50'
                }`}
              >
                <div className="min-w-0">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-serif text-lg font-medium text-ink">
                      {pack.label}
                    </span>
                    <span className="rounded-full border border-sand bg-stone px-2.5 py-0.5 text-xs font-semibold text-ink tabular-nums">
                      {pack.count} món
                    </span>
                    {isCurrent && (
                      <span className="rounded-full bg-terra-wash px-2.5 py-0.5 text-xs font-semibold text-terra-ink">
                        Đang dùng
                      </span>
                    )}
                  </div>
                  <p className="m-0 mt-1 text-xs leading-relaxed text-umber">
                    {pack.summary}
                  </p>
                </div>
                {mutatingSample ? (
                  <Loader2 className="mt-1 h-4 w-4 shrink-0 animate-spin text-terra-ink" aria-hidden="true" />
                ) : null}
              </button>
            );
          })}
        </div>

        {hasSampleItems && (
          <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-sand pt-4">
            {!confirmClearSample && (
              <button
                type="button"
                onClick={() => setConfirmClearSample(true)}
                disabled={mutatingSample}
                className="btn-ghost !min-h-[44px] !px-3 text-sm text-danger hover:bg-danger-bg hover:text-danger"
              >
                <Trash2 className="h-4 w-4" aria-hidden="true" />
                <span>Xóa toàn bộ đồ mẫu</span>
              </button>
            )}
            <CollapsiblePanel open={confirmClearSample} className="w-full">
              <div className="flex w-full flex-wrap items-center justify-between gap-2 rounded-2xl border border-danger/25 bg-danger-bg px-4 py-2.5">
                <span className="text-xs font-medium text-danger">
                  Xóa hết các món gắn nhãn Mẫu?
                </span>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setConfirmClearSample(false)}
                    className="min-h-[40px] rounded-full px-3 text-xs font-medium text-ink hover:bg-surface cursor-pointer"
                  >
                    Hủy
                  </button>
                  <button
                    type="button"
                    onClick={() => void handleClearSamples()}
                    disabled={mutatingSample}
                    className="min-h-[40px] rounded-full bg-danger px-4 text-xs font-semibold text-surface cursor-pointer disabled:opacity-60"
                  >
                    {mutatingSample ? 'Đang xóa…' : 'Xác nhận xóa'}
                  </button>
                </div>
              </div>
            </CollapsiblePanel>
          </div>
        )}
      </AtelierModalBackdrop>

      <AnimatePresence>
        {statusToast && (
          <motion.div
            role="status"
            initial={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 12 }}
            animate={prefersReduced ? { opacity: 1 } : { opacity: 1, y: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 8 }}
            transition={prefersReduced ? { duration: 0 } : { duration: 0.2 }}
            className="fixed bottom-24 left-1/2 z-50 flex -translate-x-1/2 items-center gap-2 rounded-full border border-sand bg-espresso px-4 py-2.5 text-sm font-medium text-alabaster shadow-lg md:bottom-6"
          >
            <Check className="h-4 w-4 text-sage-mist" aria-hidden="true" />
            <span>{statusToast}</span>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
