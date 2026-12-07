import { useEffect, useState, type KeyboardEvent } from 'react';
import {
  formatHourUtcWithLocal,
  getBucketTotalRequests,
  getDailyHourlyTotal,
  isHourlyActivityEmpty,
  pickDefaultSelectedHour,
  type HourlyTelemetryBucket,
} from '../../data/adminModels';

interface AdminHourlyChartProps {
  hourlyUtc: readonly HourlyTelemetryBucket[];
  generatedAtUtc: string;
  utcDate: string;
}

export function AdminHourlyChart({
  hourlyUtc,
  generatedAtUtc,
  utcDate,
}: AdminHourlyChartProps) {
  const [selectedHour, setSelectedHour] = useState<number>(() =>
    pickDefaultSelectedHour(hourlyUtc, generatedAtUtc),
  );

  useEffect(() => {
    setSelectedHour(pickDefaultSelectedHour(hourlyUtc, generatedAtUtc));
  }, [hourlyUtc, generatedAtUtc]);

  const totalDaily = getDailyHourlyTotal(hourlyUtc);
  const empty = isHourlyActivityEmpty(hourlyUtc);

  const maxTotal = hourlyUtc.reduce(
    (max, bucket) => Math.max(max, getBucketTotalRequests(bucket)),
    0,
  );
  const yMax = Math.max(4, Math.ceil(maxTotal / 2) * 2);
  const yMid = Math.round(yMax / 2);

  const parsedGenerated = new Date(generatedAtUtc);
  const currentUtcHour = Number.isNaN(parsedGenerated.getTime())
    ? -1
    : parsedGenerated.getUTCHours();

  const selectedBucket =
    hourlyUtc.find((b) => b.hourUtc === selectedHour) ??
    hourlyUtc[0] ?? {
      hourUtc: 0,
      llmRequests: 0,
      recognitionRequests: 0,
      tryOnRequests: 0,
      tryOnCacheHits: 0,
      weatherRequests: 0,
      fallbacks: 0,
      errors: 0,
      rateLimited: 0,
    };

  const selectedTotal = getBucketTotalRequests(selectedBucket);
  const selectedTime = formatHourUtcWithLocal(selectedBucket.hourUtc);

  const handleBarKeyDown = (e: KeyboardEvent<HTMLButtonElement>, hourUtc: number) => {
    if (e.key === 'ArrowRight') {
      e.preventDefault();
      setSelectedHour((hourUtc + 1) % 24);
    } else if (e.key === 'ArrowLeft') {
      e.preventDefault();
      setSelectedHour((hourUtc + 23) % 24);
    }
  };

  return (
    <section
      aria-labelledby="admin-hourly-heading"
      className="rounded-[24px] border border-sand bg-surface p-5 sm:p-6"
    >
      <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
        <div>
          <h2 id="admin-hourly-heading" className="m-0 font-serif text-2xl text-ink">
            Lưu lượng AI theo 24 giờ
          </h2>
          <p className="m-0 mt-1 text-sm text-umber">
            Ngày hệ thống <span className="font-medium text-ink tabular-nums">{utcDate}</span> · Tổng{' '}
            <span className="font-medium text-ink tabular-nums">{totalDaily}</span> lượt gọi · Bấm từng
            cột giờ để xem chi tiết
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-x-4 gap-y-1.5 text-xs text-umber">
          <span className="inline-flex items-center gap-1.5">
            <span className="h-2.5 w-2.5 rounded-xs bg-espresso" aria-hidden="true" />
            Phối đồ &amp; Nhận diện
          </span>
          <span className="inline-flex items-center gap-1.5">
            <span className="h-2.5 w-2.5 rounded-xs bg-terra" aria-hidden="true" />
            Thử đồ AI
          </span>
          <span className="inline-flex items-center gap-1.5">
            <span className="h-2.5 w-2.5 rounded-xs bg-sage" aria-hidden="true" />
            Thời tiết
          </span>
          <span className="inline-flex items-center gap-1.5">
            <span className="h-2 w-2 rounded-full bg-danger" aria-hidden="true" />
            Có lỗi / bị chặn
          </span>
        </div>
      </div>

      {/* Zero-based 24-hour stacked bar chart */}
      <div className="relative mt-6">
        <div className="flex gap-2 sm:gap-3">
          {/* Y-axis labels */}
          <div
            aria-hidden="true"
            className="flex h-40 w-7 shrink-0 flex-col justify-between pb-1 text-right text-[11px] text-umber tabular-nums sm:h-48 sm:w-8"
          >
            <span>{yMax}</span>
            <span>{yMid}</span>
            <span>0</span>
          </div>

          {/* Gridlines + 24 interactive column buttons */}
          <div className="relative min-w-0 flex-1">
            <div
              aria-hidden="true"
              className="pointer-events-none absolute inset-0 flex flex-col justify-between pb-1"
            >
              <div className="border-t border-dashed border-sand/70" />
              <div className="border-t border-dashed border-sand/70" />
              <div className="border-t border-sand" />
            </div>

            <div
              role="group"
              aria-label="Biểu đồ lưu lượng 24 giờ theo giờ hệ thống UTC"
              className="relative grid h-40 grid-cols-[repeat(24,minmax(0,1fr))] items-end gap-[2px] pb-1 sm:h-48 sm:gap-1.5"
            >
              {hourlyUtc.map((bucket) => {
                const aiCore = bucket.llmRequests + bucket.recognitionRequests;
                const tryOn = bucket.tryOnRequests;
                const weather = bucket.weatherRequests;
                const total = aiCore + tryOn + weather;
                const hasAlert = bucket.errors > 0 || bucket.rateLimited > 0;
                const isSelected = bucket.hourUtc === selectedHour;
                const isCurrentHour = bucket.hourUtc === currentUtcHour;

                const totalPct = total > 0 ? Math.max(6, (total / yMax) * 100) : 0;
                const coreShare = total > 0 ? (aiCore / total) * 100 : 0;
                const tryOnShare = total > 0 ? (tryOn / total) * 100 : 0;
                const weatherShare = total > 0 ? (weather / total) * 100 : 0;

                const hh = String(bucket.hourUtc).padStart(2, '0');

                return (
                  <button
                    key={bucket.hourUtc}
                    type="button"
                    onClick={() => setSelectedHour(bucket.hourUtc)}
                    onKeyDown={(e) => handleBarKeyDown(e, bucket.hourUtc)}
                    aria-pressed={isSelected}
                    aria-label={`Khung giờ ${hh}:00–${hh}:59 UTC: ${total} lượt gọi${hasAlert ? `, ${bucket.errors} lỗi, ${bucket.rateLimited} bị chặn` : ''}`}
                    className={`group relative flex h-full w-full cursor-pointer flex-col items-center justify-end rounded-t-md border-0 bg-transparent p-0 transition-colors focus-visible:outline-2 focus-visible:outline-terra-ink ${
                      isSelected ? 'bg-terra-wash/75 ring-1 ring-terra/35' : 'hover:bg-stone/65'
                    }`}
                  >
                    {hasAlert && (
                      <span
                        aria-hidden="true"
                        className="mb-1 h-1.5 w-1.5 shrink-0 rounded-full bg-danger sm:h-2 sm:w-2"
                      />
                    )}

                    {total > 0 ? (
                      <div
                        style={{ height: `${Math.min(96, totalPct)}%` }}
                        className="flex w-full max-w-[20px] flex-col overflow-hidden rounded-t-[3px] shadow-2xs"
                      >
                        {aiCore > 0 && (
                          <span
                            style={{ height: `${coreShare}%` }}
                            className="w-full bg-espresso transition-opacity group-hover:opacity-90"
                          />
                        )}
                        {tryOn > 0 && (
                          <span
                            style={{ height: `${tryOnShare}%` }}
                            className="w-full bg-terra transition-opacity group-hover:opacity-90"
                          />
                        )}
                        {weather > 0 && (
                          <span
                            style={{ height: `${weatherShare}%` }}
                            className="w-full bg-sage transition-opacity group-hover:opacity-90"
                          />
                        )}
                      </div>
                    ) : (
                      <span
                        aria-hidden="true"
                        className={`h-[2px] w-full max-w-[16px] rounded-full ${
                          isSelected ? 'bg-terra' : 'bg-sand/80'
                        }`}
                      />
                    )}

                    {isCurrentHour && (
                      <span
                        aria-hidden="true"
                        title="Khung giờ hiện tại"
                        className="absolute -bottom-1.5 h-1 w-1 rounded-full bg-terra-ink"
                      />
                    )}
                  </button>
                );
              })}
            </div>
          </div>
        </div>

        {/* Empty-day calm overlay message */}
        {empty && (
          <div className="mt-3 rounded-xl border border-sand/80 bg-alabaster px-3.5 py-2.5 text-xs text-umber">
            Chưa có lượt gọi AI nào từ lúc máy chủ bật — biểu đồ sẽ tự cập nhật ngay sau lượt dùng
            đầu tiên.
          </div>
        )}

        {/* X-axis sparse ticks */}
        <div className="mt-2 flex items-center justify-between pl-9 text-[11px] text-umber tabular-nums sm:pl-11">
          <span>00h</span>
          <span>06h</span>
          <span>12h</span>
          <span>18h</span>
          <span>23h (UTC)</span>
        </div>
      </div>

      {/* Fixed detail strip for selected hour (works identically on tap, click, and keyboard) */}
      <div
        aria-live="polite"
        className="mt-5 rounded-2xl border border-sand/90 bg-alabaster p-4"
      >
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-sand/80 pb-3">
          <div>
            <p className="m-0 text-xs font-medium uppercase tracking-[0.08em] text-terra-ink">
              Chi tiết khung giờ đang chọn
            </p>
            <p className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedTime.utcLabel} · {selectedTime.localLabel}
            </p>
          </div>
          <span className="rounded-full border border-sand bg-surface px-3 py-1 text-xs font-medium text-ink tabular-nums">
            Tổng {selectedTotal} lượt
          </span>
        </div>

        <dl className="m-0 mt-3 grid grid-cols-2 gap-x-4 gap-y-2.5 text-xs sm:grid-cols-3 lg:grid-cols-7">
          <div>
            <dt className="text-umber">Phối đồ &amp; Lịch</dt>
            <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedBucket.llmRequests}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Nhận diện ảnh</dt>
            <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedBucket.recognitionRequests}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Thử đồ AI</dt>
            <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedBucket.tryOnRequests}
              {selectedBucket.tryOnCacheHits > 0 && (
                <span className="ml-1 text-xs font-normal text-sage">
                  ({selectedBucket.tryOnCacheHits} đệm)
                </span>
              )}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Thời tiết</dt>
            <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedBucket.weatherRequests}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Chuyển dự phòng</dt>
            <dd className="m-0 mt-0.5 text-sm font-semibold text-ink tabular-nums">
              {selectedBucket.fallbacks}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Lỗi xử lý</dt>
            <dd
              className={`m-0 mt-0.5 text-sm font-semibold tabular-nums ${
                selectedBucket.errors > 0 ? 'text-danger' : 'text-ink'
              }`}
            >
              {selectedBucket.errors}
            </dd>
          </div>
          <div>
            <dt className="text-umber">Bị chặn hạn mức</dt>
            <dd
              className={`m-0 mt-0.5 text-sm font-semibold tabular-nums ${
                selectedBucket.rateLimited > 0 ? 'text-terra-ink' : 'text-ink'
              }`}
            >
              {selectedBucket.rateLimited}
            </dd>
          </div>
        </dl>
      </div>
    </section>
  );
}
