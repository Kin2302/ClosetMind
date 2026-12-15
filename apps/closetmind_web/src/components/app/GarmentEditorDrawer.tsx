import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type ChangeEvent,
  type DragEvent,
  type FormEvent,
} from 'react';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { CollapsiblePanel, ShimmerCta } from '../motion/AtelierMotion';
import {
  Check,
  ChevronDown,
  ImagePlus,
  Loader2,
  RefreshCw,
  Sparkles,
  Upload,
  X,
} from 'lucide-react';
import type { GarmentItem } from '../../data/sampleGarments';
import {
  COLOR_LABELS,
  COLOR_SWATCHES,
  EDITABLE_CATEGORIES,
  FIT_LABELS,
  FORMALITY_LABELS,
  OCCASION_LABELS,
  PATTERN_LABELS,
  WEATHER_WEIGHT_LABELS,
  categoryLabel,
  formatVnd,
} from '../../data/wardrobeCatalog';
import { resolveGarmentImageUrl, type GarmentFormInput } from '../../data/wardrobeRepo';
import {
  recognitionStatusNotice,
  type GarmentRecognitionResult,
} from '../../lib/garmentMediaService';
import { prepareGarmentImage, type PreparedImage } from '../../lib/imagePrepare';
import {
  hasSemanticGarmentChanged,
  type GarmentSemanticSnapshot,
} from '../../lib/garmentEmbedService';

export interface HiddenAiMeta {
  enLabel: string | null;
  lifeTags: string[];
  refreshMetadata: boolean;
}

export interface GarmentEditorSubmitPayload {
  form: GarmentFormInput;
  newImage: PreparedImage | null;
  hiddenAiMeta: HiddenAiMeta;
}

interface EditorFormState {
  name: string;
  category: string;
  subcategory: string;
  colors: string[];
  occasions: string[];
  pattern: string | null;
  fit: string | null;
  formality: string | null;
  weatherWeight: string | null;
  priceText: string;
  styleTagsText: string;
  detailsText: string;
}

const COLOR_KEYS = Object.keys(COLOR_LABELS);
const OCCASION_KEYS = Object.keys(OCCASION_LABELS);
const FIT_KEYS = Object.keys(FIT_LABELS);
const PATTERN_KEYS = Object.keys(PATTERN_LABELS);
const FORMALITY_KEYS = Object.keys(FORMALITY_LABELS);
const WEATHER_WEIGHT_KEYS = Object.keys(WEATHER_WEIGHT_LABELS);

function buildInitialFormState(item: GarmentItem | null): EditorFormState {
  if (!item) {
    return {
      name: '',
      category: 'top',
      subcategory: '',
      colors: [],
      occasions: ['casual'],
      pattern: null,
      fit: null,
      formality: null,
      weatherWeight: null,
      priceText: '',
      styleTagsText: '',
      detailsText: '',
    };
  }
  return {
    name: item.name,
    category: (EDITABLE_CATEGORIES as readonly string[]).includes(item.category)
      ? item.category
      : 'top',
    subcategory: item.subcategory ?? '',
    colors: [...item.colors],
    occasions: [...item.occasions],
    pattern: item.pattern,
    fit: item.fit,
    formality: item.formality,
    weatherWeight: item.weatherWeight,
    priceText: item.price != null ? String(item.price) : '',
    styleTagsText: item.styleTags.join(', '),
    detailsText: item.details.join(', '),
  };
}

function splitCommaTags(raw: string, maxItems: number, maxLen: number): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const part of raw.split(',')) {
    const clean = part.trim().slice(0, maxLen);
    if (!clean) continue;
    const key = clean.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(clean);
    if (out.length >= maxItems) break;
  }
  return out;
}

export function GarmentEditorDrawer({
  open,
  mode,
  initialItem,
  onClose,
  onRecognizeImage,
  onSubmit,
}: {
  open: boolean;
  mode: 'create' | 'edit';
  initialItem: GarmentItem | null;
  onClose: () => void;
  onRecognizeImage: (
    prepared: PreparedImage,
    signal: AbortSignal,
  ) => Promise<GarmentRecognitionResult>;
  onSubmit: (payload: GarmentEditorSubmitPayload) => Promise<void>;
}) {
  const prefersReduced = useReducedMotion();
  const fileInputRef = useRef<HTMLInputElement>(null);
  const recognizeAbortRef = useRef<AbortController | null>(null);
  const previewObjectUrlRef = useRef<string | null>(null);

  const [form, setForm] = useState<EditorFormState>(() => buildInitialFormState(initialItem));
  const [newImage, setNewImage] = useState<PreparedImage | null>(null);
  const [newImagePreviewUrl, setNewImagePreviewUrl] = useState<string | null>(null);
  const [dragActive, setDragActive] = useState(false);

  const [recognizing, setRecognizing] = useState(false);
  const [aiStatusText, setAiStatusText] = useState<string | null>(null);
  const [aiNotice, setAiNotice] = useState<string | null>(null);
  const [aiFilledCount, setAiFilledCount] = useState(0);

  const [detailsOpen, setDetailsOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [nameError, setNameError] = useState<string | null>(null);
  const [submitError, setSubmitError] = useState<string | null>(null);
  const [recognizedMeta, setRecognizedMeta] = useState<{
    enLabel: string | null;
    lifeTags: string[];
    baseline: GarmentSemanticSnapshot;
  } | null>(null);

  const clearNewImagePreview = () => {
    if (previewObjectUrlRef.current) {
      URL.revokeObjectURL(previewObjectUrlRef.current);
      previewObjectUrlRef.current = null;
    }
    setNewImagePreviewUrl(null);
  };

  const abortRecognition = () => {
    if (recognizeAbortRef.current) {
      recognizeAbortRef.current.abort();
      recognizeAbortRef.current = null;
    }
  };

  useEffect(() => {
    if (!open) {
      abortRecognition();
      clearNewImagePreview();
      setNewImage(null);
      setRecognizing(false);
      setAiStatusText(null);
      setAiNotice(null);
      setAiFilledCount(0);
      setDetailsOpen(false);
      setSaving(false);
      setNameError(null);
      setSubmitError(null);
      setRecognizedMeta(null);
      return;
    }

    setForm(buildInitialFormState(mode === 'edit' ? initialItem : null));
    clearNewImagePreview();
    setNewImage(null);
    setRecognizing(false);
    setAiStatusText(null);
    setAiNotice(null);
    setAiFilledCount(0);
    setDetailsOpen(false);
    setSaving(false);
    setNameError(null);
    setSubmitError(null);
    setRecognizedMeta(null);
  }, [open, mode, initialItem?.id]);

  useEffect(() => {
    return () => {
      abortRecognition();
      if (previewObjectUrlRef.current) {
        URL.revokeObjectURL(previewObjectUrlRef.current);
        previewObjectUrlRef.current = null;
      }
    };
  }, []);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !saving) {
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, saving, onClose]);

  const existingImageUrl =
    mode === 'edit' && initialItem ? resolveGarmentImageUrl(initialItem) : null;
  const activePreviewUrl = newImagePreviewUrl ?? existingImageUrl;

  const extraFieldsFilledCount = useMemo(() => {
    let count = 0;
    if (form.subcategory.trim()) count++;
    if (form.fit) count++;
    if (form.pattern) count++;
    if (form.formality) count++;
    if (form.weatherWeight) count++;
    if (form.priceText.trim()) count++;
    if (form.styleTagsText.trim()) count++;
    if (form.detailsText.trim()) count++;
    return count;
  }, [form]);

  const parsedPrice = useMemo(() => {
    const digits = form.priceText.replace(/\D+/g, '');
    if (!digits) return null;
    const n = Number.parseInt(digits, 10);
    return Number.isFinite(n) ? n : null;
  }, [form.priceText]);

  const runRecognition = async (prepared: PreparedImage) => {
    abortRecognition();
    const controller = new AbortController();
    recognizeAbortRef.current = controller;

    setRecognizing(true);
    setAiStatusText(null);
    setAiNotice(null);

    try {
      const result = await onRecognizeImage(prepared, controller.signal);
      if (controller.signal.aborted) return;

      if (result.imageStatus !== 'single') {
        setAiNotice(recognitionStatusNotice(result.imageStatus));
        return;
      }

      let extraCount = 0;
      if (result.subcategory) extraCount++;
      if (result.fit) extraCount++;
      if (result.pattern) extraCount++;
      if (result.formality) extraCount++;
      if (result.weatherWeight) extraCount++;
      if (result.styleTags.length > 0) extraCount++;
      if (result.details.length > 0) extraCount++;

      setForm((prev) => {
        const nextForm: EditorFormState = {
          ...prev,
          name: result.name || prev.name,
          category:
            result.category && result.category !== 'unknown'
              ? result.category
              : prev.category,
          subcategory: result.subcategory ?? prev.subcategory,
          colors: result.colors.length > 0 ? result.colors.slice(0, 5) : prev.colors,
          pattern: result.pattern ?? prev.pattern,
          fit: result.fit ?? prev.fit,
          formality: result.formality ?? prev.formality,
          weatherWeight: result.weatherWeight ?? prev.weatherWeight,
          styleTagsText:
            result.styleTags.length > 0
              ? result.styleTags.join(', ')
              : prev.styleTagsText,
          detailsText:
            result.details.length > 0 ? result.details.join(', ') : prev.detailsText,
        };
        setRecognizedMeta({
          enLabel: result.enLabel || null,
          lifeTags: result.lifeTags,
          baseline: {
            name: nextForm.name.trim(),
            category: nextForm.category || 'top',
            subcategory: nextForm.subcategory.trim() || null,
            colors: nextForm.colors,
            pattern: nextForm.pattern,
            fit: nextForm.fit,
            formality: nextForm.formality,
            weatherWeight: nextForm.weatherWeight,
            details: splitCommaTags(nextForm.detailsText, 20, 60),
            styleTags: splitCommaTags(nextForm.styleTagsText, 20, 40),
          },
        });
        return nextForm;
      });
      setNameError(null);
      setAiFilledCount(extraCount);
      setAiStatusText('AI đã điền sẵn thông tin — bạn có thể chỉnh lại nếu muốn.');
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') return;
      const msg =
        err instanceof Error && err.message
          ? err.message
          : 'Không thể nhận diện ảnh lúc này. Bạn vẫn có thể tự nhập thông tin bên dưới.';
      setAiNotice(msg);
    } finally {
      if (recognizeAbortRef.current === controller) {
        recognizeAbortRef.current = null;
        setRecognizing(false);
      }
    }
  };

  const handleFileChosen = async (file: File | null | undefined) => {
    if (!file || saving) return;
    setSubmitError(null);
    setAiNotice(null);
    setAiStatusText(null);

    try {
      const prepared = await prepareGarmentImage(file);
      clearNewImagePreview();
      const nextUrl = URL.createObjectURL(prepared.blob);
      previewObjectUrlRef.current = nextUrl;
      setNewImage(prepared);
      setNewImagePreviewUrl(nextUrl);
      void runRecognition(prepared);
    } catch (err) {
      setAiNotice(
        err instanceof Error ? err.message : 'Không thể đọc file ảnh này.',
      );
    }
  };

  const handleFileInputChange = (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    void handleFileChosen(file);
  };

  const handleDrop = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    setDragActive(false);
    const file = e.dataTransfer.files?.[0];
    void handleFileChosen(file);
  };

  const toggleColor = (code: string) => {
    setForm((prev) => {
      const exists = prev.colors.includes(code);
      if (exists) {
        return { ...prev, colors: prev.colors.filter((c) => c !== code) };
      }
      if (prev.colors.length >= 5) {
        return { ...prev, colors: [...prev.colors.slice(1), code] };
      }
      return { ...prev, colors: [...prev.colors, code] };
    });
  };

  const toggleOccasion = (code: string) => {
    setForm((prev) => {
      const exists = prev.occasions.includes(code);
      return {
        ...prev,
        occasions: exists
          ? prev.occasions.filter((o) => o !== code)
          : [...prev.occasions, code],
      };
    });
  };

  const toggleSingleCode = (
    field: 'fit' | 'pattern' | 'formality' | 'weatherWeight',
    code: string,
  ) => {
    setForm((prev) => ({
      ...prev,
      [field]: prev[field] === code ? null : code,
    }));
  };

  const handleFormSubmit = async (e: FormEvent) => {
    e.preventDefault();
    if (saving) return;

    const cleanName = form.name.trim();
    if (!cleanName) {
      setNameError('Vui lòng nhập tên món đồ.');
      return;
    }
    if (parsedPrice != null && (parsedPrice < 0 || parsedPrice > 1_000_000_000)) {
      setSubmitError('Giá mua không hợp lệ (tối đa 1.000.000.000 ₫).');
      return;
    }

    setNameError(null);
    setSubmitError(null);
    setSaving(true);
    abortRecognition();

    const payload: GarmentFormInput = {
      name: cleanName,
      category: form.category || 'top',
      subcategory: form.subcategory.trim() || null,
      colors: form.colors,
      pattern: form.pattern,
      fit: form.fit,
      formality: form.formality,
      weatherWeight: form.weatherWeight,
      details: splitCommaTags(form.detailsText, 20, 60),
      styleTags: splitCommaTags(form.styleTagsText, 20, 40),
      occasions: form.occasions,
      price: parsedPrice,
    };

    let hiddenAiMeta: HiddenAiMeta;
    if (recognizedMeta) {
      const changedSinceRecognize = hasSemanticGarmentChanged(recognizedMeta.baseline, payload);
      hiddenAiMeta = changedSinceRecognize
        ? { enLabel: null, lifeTags: [], refreshMetadata: true }
        : {
            enLabel: recognizedMeta.enLabel,
            lifeTags: recognizedMeta.lifeTags,
            refreshMetadata: false,
          };
    } else if (mode === 'edit' && initialItem) {
      const changedSinceOriginal = hasSemanticGarmentChanged(initialItem, payload);
      hiddenAiMeta = changedSinceOriginal
        ? { enLabel: null, lifeTags: [], refreshMetadata: true }
        : {
            enLabel: initialItem.enLabel ?? null,
            lifeTags: initialItem.lifeTags ?? [],
            refreshMetadata: false,
          };
    } else {
      hiddenAiMeta = { enLabel: null, lifeTags: [], refreshMetadata: true };
    }

    try {
      await onSubmit({ form: payload, newImage, hiddenAiMeta });
    } catch (err) {
      setSubmitError(
        err instanceof Error ? err.message : 'Không thể lưu món đồ lúc này. Vui lòng thử lại.',
      );
    } finally {
      setSaving(false);
    }
  };

  return (
    <AnimatePresence>
      {open && (
        <div
          className="fixed inset-0 z-50 flex justify-end"
          role="dialog"
          aria-modal="true"
          aria-labelledby="garment-editor-title"
        >
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: prefersReduced ? 0 : 0.18 }}
            onClick={() => {
              if (!saving) onClose();
            }}
            className="fixed inset-0 bg-ink/35 backdrop-blur-[2px]"
          />

          <motion.div
            initial={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            animate={prefersReduced ? { opacity: 1 } : { x: 0 }}
            exit={prefersReduced ? { opacity: 0 } : { x: '100%' }}
            transition={
              prefersReduced
                ? { duration: 0 }
                : { type: 'spring', stiffness: 320, damping: 32 }
            }
            className="relative z-10 flex h-full w-full max-w-[500px] flex-col border-l border-sand bg-alabaster text-ink shadow-2xl"
          >
            {/* Header */}
            <div className="flex items-start justify-between gap-4 border-b border-sand px-6 py-5">
              <div>
                <p className="m-0 text-[11px] font-medium uppercase tracking-[0.16em] text-umber">
                  {mode === 'create' ? 'Thêm vào tủ đồ' : 'Chỉnh sửa món đồ'}
                </p>
                <h2
                  id="garment-editor-title"
                  className="m-0 mt-1 font-serif text-2xl text-ink"
                >
                  {mode === 'create' ? 'Thêm món mới' : 'Sửa thông tin món đồ'}
                </h2>
              </div>

              <button
                type="button"
                onClick={() => {
                  if (!saving) onClose();
                }}
                disabled={saving}
                aria-label="Đóng khung chỉnh sửa món đồ"
                className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-sand bg-surface text-ink transition-colors hover:bg-stone cursor-pointer disabled:opacity-50"
              >
                <X className="h-5 w-5" aria-hidden="true" />
              </button>
            </div>

            {/* Scrollable Body + Sticky Footer inside Form */}
            <form onSubmit={handleFormSubmit} className="flex min-h-0 flex-1 flex-col">
              <div className="flex-1 space-y-6 overflow-y-auto overscroll-contain px-6 py-5">
                {/* Photo Upload & AI Recognition Zone */}
                <div className="space-y-2.5">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-xs font-medium uppercase tracking-wider text-umber">
                      Ảnh món đồ
                    </span>
                    {newImage && !recognizing && (
                      <button
                        type="button"
                        onClick={() => void runRecognition(newImage)}
                        className="inline-flex min-h-[36px] items-center gap-1.5 rounded-full px-2.5 text-xs font-medium text-terra-ink hover:bg-terra-wash cursor-pointer"
                      >
                        <RefreshCw className="h-3.5 w-3.5" aria-hidden="true" />
                        Nhận diện lại
                      </button>
                    )}
                  </div>

                  <input
                    ref={fileInputRef}
                    id="garment-photo-input"
                    type="file"
                    accept="image/jpeg,image/png,image/webp"
                    onChange={handleFileInputChange}
                    className="sr-only"
                  />

                  <div
                    onDragOver={(e) => {
                      e.preventDefault();
                      setDragActive(true);
                    }}
                    onDragLeave={() => setDragActive(false)}
                    onDrop={handleDrop}
                    className={`rounded-2xl border transition-colors ${
                      dragActive
                        ? 'border-terra bg-terra-wash/60'
                        : 'border-dashed border-sand bg-surface'
                    }`}
                  >
                    {activePreviewUrl ? (
                      <div className="flex items-center gap-4 p-3.5">
                        <div className="h-24 w-20 shrink-0 overflow-hidden rounded-xl border border-sand bg-stone">
                          <img
                            src={activePreviewUrl}
                            alt="Xem trước ảnh món đồ"
                            className="h-full w-full object-cover"
                          />
                        </div>
                        <div className="min-w-0 flex-1 space-y-2">
                          <p className="m-0 text-sm font-medium text-ink">
                            {newImage ? 'Ảnh mới đã sẵn sàng' : 'Ảnh hiện tại của món đồ'}
                          </p>
                          <button
                            type="button"
                            onClick={() => fileInputRef.current?.click()}
                            disabled={saving}
                            className="btn-secondary !min-h-[44px] !px-4 text-xs"
                          >
                            <Upload className="h-3.5 w-3.5" aria-hidden="true" />
                            Đổi ảnh khác
                          </button>
                        </div>
                      </div>
                    ) : (
                      <button
                        type="button"
                        onClick={() => fileInputRef.current?.click()}
                        disabled={saving}
                        className="flex min-h-[132px] w-full flex-col items-center justify-center gap-2 rounded-2xl border-0 bg-transparent px-4 py-5 text-center cursor-pointer hover:bg-stone/50"
                      >
                        <span className="flex h-11 w-11 items-center justify-center rounded-full border border-sand bg-alabaster text-umber">
                          <ImagePlus className="h-5 w-5" aria-hidden="true" />
                        </span>
                        <span className="text-sm font-medium text-ink">
                          Chọn hoặc kéo ảnh món đồ vào đây
                        </span>
                        <span className="text-xs text-umber">
                          JPG, PNG hoặc WebP · AI tự nhận diện tên, nhóm và màu sắc
                        </span>
                      </button>
                    )}
                  </div>

                  {recognizing && (
                    <div
                      role="status"
                      className="flex items-center gap-2.5 rounded-2xl border border-sand bg-stone px-4 py-3 text-xs font-medium text-ink"
                    >
                      <Loader2 className="h-4 w-4 shrink-0 animate-spin text-terra-ink" aria-hidden="true" />
                      <span>AI đang đọc thông tin món đồ… Bạn vẫn có thể tự nhập bên dưới.</span>
                    </div>
                  )}

                  {!recognizing && aiStatusText && (
                    <div
                      role="status"
                      className="flex items-center gap-2.5 rounded-2xl border border-sage/25 bg-sage-mist px-4 py-3 text-xs font-medium text-sage"
                    >
                      <Sparkles className="h-4 w-4 shrink-0" aria-hidden="true" />
                      <span>{aiStatusText}</span>
                    </div>
                  )}

                  {!recognizing && aiNotice && (
                    <div
                      role="status"
                      className="flex flex-wrap items-center justify-between gap-2.5 rounded-2xl border border-terra/25 bg-terra-wash px-4 py-3 text-xs text-terra-ink"
                    >
                      <span className="min-w-0 flex-1">{aiNotice}</span>
                      {newImage && (
                        <button
                          type="button"
                          onClick={() => void runRecognition(newImage)}
                          className="inline-flex min-h-[36px] shrink-0 items-center gap-1.5 rounded-full border border-terra/30 bg-surface px-3 text-xs font-medium text-terra-ink hover:bg-stone cursor-pointer"
                        >
                          <RefreshCw className="h-3.5 w-3.5" aria-hidden="true" />
                          Thử nhận diện lại
                        </button>
                      )}
                    </div>
                  )}
                </div>

                {/* Core Field 1: Name */}
                <div className="space-y-2">
                  <label
                    htmlFor="garment-editor-name"
                    className="block text-xs font-medium uppercase tracking-wider text-umber"
                  >
                    Tên món đồ
                  </label>
                  <input
                    id="garment-editor-name"
                    type="text"
                    maxLength={120}
                    value={form.name}
                    onChange={(e) => {
                      setForm((prev) => ({ ...prev, name: e.target.value }));
                      if (nameError && e.target.value.trim()) setNameError(null);
                    }}
                    placeholder="Ví dụ: Áo sơ mi trắng cổ đức"
                    className="min-h-[44px] w-full rounded-xl border border-sand bg-surface px-4 text-base text-ink placeholder:text-umber"
                  />
                  {nameError && (
                    <p role="alert" className="m-0 text-xs text-danger">
                      {nameError}
                    </p>
                  )}
                </div>

                {/* Core Field 2: Category */}
                <div className="space-y-2">
                  <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                    Nhóm đồ
                  </span>
                  <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Chọn nhóm đồ">
                    {EDITABLE_CATEGORIES.map((cat) => {
                      const active = form.category === cat;
                      return (
                        <button
                          key={cat}
                          type="button"
                          role="radio"
                          aria-checked={active}
                          onClick={() => setForm((prev) => ({ ...prev, category: cat }))}
                          className={`inline-flex min-h-[44px] items-center rounded-full border px-4 text-sm font-medium transition-colors cursor-pointer ${
                            active
                              ? 'border-espresso bg-espresso text-alabaster'
                              : 'border-sand bg-surface text-ink hover:bg-stone'
                          }`}
                        >
                          {categoryLabel(cat)}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {/* Core Field 3: Colors */}
                <div className="space-y-2">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-xs font-medium uppercase tracking-wider text-umber">
                      Màu sắc
                    </span>
                    <span className="text-xs text-umber tabular-nums">
                      Đã chọn {form.colors.length}/5
                    </span>
                  </div>
                  <div className="flex flex-wrap gap-2">
                    {COLOR_KEYS.map((code) => {
                      const active = form.colors.includes(code);
                      return (
                        <button
                          key={code}
                          type="button"
                          aria-pressed={active}
                          onClick={() => toggleColor(code)}
                          className={`inline-flex min-h-[44px] items-center gap-2 rounded-full border px-3.5 text-sm transition-colors cursor-pointer ${
                            active
                              ? 'border-terra/40 bg-terra-wash font-medium text-terra-ink'
                              : 'border-sand bg-surface text-ink hover:bg-stone'
                          }`}
                        >
                          <span
                            className="h-3.5 w-3.5 rounded-full border border-ink/15"
                            style={{ backgroundColor: COLOR_SWATCHES[code] }}
                            aria-hidden="true"
                          />
                          <span>{COLOR_LABELS[code]}</span>
                          {active && <Check className="h-3.5 w-3.5" aria-hidden="true" />}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {/* Core Field 4: Occasions */}
                <div className="space-y-2">
                  <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                    Dịp mặc
                  </span>
                  <div className="flex flex-wrap gap-2">
                    {OCCASION_KEYS.map((code) => {
                      const active = form.occasions.includes(code);
                      return (
                        <button
                          key={code}
                          type="button"
                          aria-pressed={active}
                          onClick={() => toggleOccasion(code)}
                          className={`inline-flex min-h-[44px] items-center gap-2 rounded-full border px-4 text-sm transition-colors cursor-pointer ${
                            active
                              ? 'border-espresso bg-espresso font-medium text-alabaster'
                              : 'border-sand bg-surface text-ink hover:bg-stone'
                          }`}
                        >
                          {OCCASION_LABELS[code]}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {/* Collapsible Extra Details */}
                <div className="rounded-2xl border border-sand bg-surface">
                  <button
                    type="button"
                    aria-expanded={detailsOpen}
                    onClick={() => setDetailsOpen((prev) => !prev)}
                    className="flex min-h-[48px] w-full items-center justify-between gap-3 px-4 py-3 text-left cursor-pointer"
                  >
                    <div className="min-w-0">
                      <span className="block text-sm font-medium text-ink">Chi tiết thêm</span>
                      <span className="block text-xs text-umber">
                        {aiFilledCount > 0
                          ? `AI đã điền ${aiFilledCount} mục`
                          : extraFieldsFilledCount > 0
                            ? `Đã có ${extraFieldsFilledCount} mục`
                            : 'Phom dáng, họa tiết, giá mua…'}
                      </span>
                    </div>
                    <ChevronDown
                      className={`h-4 w-4 shrink-0 text-umber transition-transform ${
                        detailsOpen ? 'rotate-180' : ''
                      }`}
                      aria-hidden="true"
                    />
                  </button>

                  <CollapsiblePanel open={detailsOpen}>
                    <div className="space-y-5 border-t border-sand px-4 py-4">
                      {/* Subcategory */}
                      <div className="space-y-1.5">
                        <label
                          htmlFor="garment-editor-subcategory"
                          className="block text-xs font-medium uppercase tracking-wider text-umber"
                        >
                          Loại cụ thể
                        </label>
                        <input
                          id="garment-editor-subcategory"
                          type="text"
                          maxLength={60}
                          value={form.subcategory}
                          onChange={(e) =>
                            setForm((prev) => ({ ...prev, subcategory: e.target.value }))
                          }
                          placeholder="Ví dụ: Áo len cardigan, Quần ống suông"
                          className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber"
                        />
                      </div>

                      {/* Fit */}
                      <div className="space-y-2">
                        <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                          Phom dáng
                        </span>
                        <div className="flex flex-wrap gap-2">
                          {FIT_KEYS.map((code) => {
                            const active = form.fit === code;
                            return (
                              <button
                                key={code}
                                type="button"
                                aria-pressed={active}
                                onClick={() => toggleSingleCode('fit', code)}
                                className={`inline-flex min-h-[44px] items-center rounded-full border px-3.5 text-sm transition-colors cursor-pointer ${
                                  active
                                    ? 'border-espresso bg-espresso font-medium text-alabaster'
                                    : 'border-sand bg-alabaster text-ink hover:bg-stone'
                                }`}
                              >
                                {FIT_LABELS[code]}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      {/* Pattern */}
                      <div className="space-y-2">
                        <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                          Họa tiết
                        </span>
                        <div className="flex flex-wrap gap-2">
                          {PATTERN_KEYS.map((code) => {
                            const active = form.pattern === code;
                            return (
                              <button
                                key={code}
                                type="button"
                                aria-pressed={active}
                                onClick={() => toggleSingleCode('pattern', code)}
                                className={`inline-flex min-h-[44px] items-center rounded-full border px-3.5 text-sm transition-colors cursor-pointer ${
                                  active
                                    ? 'border-espresso bg-espresso font-medium text-alabaster'
                                    : 'border-sand bg-alabaster text-ink hover:bg-stone'
                                }`}
                              >
                                {PATTERN_LABELS[code]}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      {/* Formality */}
                      <div className="space-y-2">
                        <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                          Độ trang trọng
                        </span>
                        <div className="flex flex-wrap gap-2">
                          {FORMALITY_KEYS.map((code) => {
                            const active = form.formality === code;
                            return (
                              <button
                                key={code}
                                type="button"
                                aria-pressed={active}
                                onClick={() => toggleSingleCode('formality', code)}
                                className={`inline-flex min-h-[44px] items-center rounded-full border px-3.5 text-sm transition-colors cursor-pointer ${
                                  active
                                    ? 'border-espresso bg-espresso font-medium text-alabaster'
                                    : 'border-sand bg-alabaster text-ink hover:bg-stone'
                                }`}
                              >
                                {FORMALITY_LABELS[code]}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      {/* Weather Weight */}
                      <div className="space-y-2">
                        <span className="block text-xs font-medium uppercase tracking-wider text-umber">
                          Độ dày thời tiết
                        </span>
                        <div className="flex flex-wrap gap-2">
                          {WEATHER_WEIGHT_KEYS.map((code) => {
                            const active = form.weatherWeight === code;
                            return (
                              <button
                                key={code}
                                type="button"
                                aria-pressed={active}
                                onClick={() => toggleSingleCode('weatherWeight', code)}
                                className={`inline-flex min-h-[44px] items-center rounded-full border px-3.5 text-sm transition-colors cursor-pointer ${
                                  active
                                    ? 'border-espresso bg-espresso font-medium text-alabaster'
                                    : 'border-sand bg-alabaster text-ink hover:bg-stone'
                                }`}
                              >
                                {WEATHER_WEIGHT_LABELS[code]}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      {/* Purchase Price */}
                      <div className="space-y-1.5">
                        <div className="flex items-center justify-between gap-2">
                          <label
                            htmlFor="garment-editor-price"
                            className="text-xs font-medium uppercase tracking-wider text-umber"
                          >
                            Giá mua (tùy chọn)
                          </label>
                          {parsedPrice != null && (
                            <span className="text-xs font-medium text-ink tabular-nums">
                              {formatVnd(parsedPrice)}
                            </span>
                          )}
                        </div>
                        <input
                          id="garment-editor-price"
                          type="text"
                          inputMode="numeric"
                          value={form.priceText}
                          onChange={(e) => {
                            const digits = e.target.value.replace(/\D+/g, '').slice(0, 10);
                            setForm((prev) => ({ ...prev, priceText: digits }));
                          }}
                          placeholder="Ví dụ: 450000"
                          className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink tabular-nums placeholder:text-umber"
                        />
                      </div>

                      {/* Style Tags */}
                      <div className="space-y-1.5">
                        <label
                          htmlFor="garment-editor-style-tags"
                          className="block text-xs font-medium uppercase tracking-wider text-umber"
                        >
                          Phong cách (cách nhau bằng dấu phẩy)
                        </label>
                        <input
                          id="garment-editor-style-tags"
                          type="text"
                          value={form.styleTagsText}
                          onChange={(e) =>
                            setForm((prev) => ({ ...prev, styleTagsText: e.target.value }))
                          }
                          placeholder="Ví dụ: tối giản, hàn quốc"
                          className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber"
                        />
                      </div>

                      {/* Details */}
                      <div className="space-y-1.5">
                        <label
                          htmlFor="garment-editor-details"
                          className="block text-xs font-medium uppercase tracking-wider text-umber"
                        >
                          Chi tiết nổi bật (cách nhau bằng dấu phẩy)
                        </label>
                        <input
                          id="garment-editor-details"
                          type="text"
                          value={form.detailsText}
                          onChange={(e) =>
                            setForm((prev) => ({ ...prev, detailsText: e.target.value }))
                          }
                          placeholder="Ví dụ: Cổ tròn, Cài nút trước"
                          className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-base text-ink placeholder:text-umber"
                        />
                      </div>
                    </div>
                  </CollapsiblePanel>
                </div>
              </div>

              {/* Sticky Footer */}
              <div className="border-t border-sand bg-alabaster px-6 py-4">
                {submitError && (
                  <div
                    role="alert"
                    className="mb-3 rounded-2xl border border-danger/25 bg-danger-bg px-3.5 py-2.5 text-xs text-danger"
                  >
                    {submitError}
                  </div>
                )}

                <div className="flex items-center justify-end gap-3">
                  <button
                    type="button"
                    onClick={onClose}
                    disabled={saving}
                    className="btn-secondary !px-5"
                  >
                    Hủy
                  </button>
                  <ShimmerCta type="submit" disabled={saving} className="flex-1 sm:flex-none">
                    {saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />}
                    {saving
                      ? newImage
                        ? 'Đang tải ảnh & lưu…'
                        : 'Đang lưu…'
                      : mode === 'create'
                        ? 'Lưu vào tủ đồ'
                        : 'Lưu thay đổi'}
                  </ShimmerCta>
                </div>
              </div>
            </form>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  );
}
