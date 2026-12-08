import { useRef, useState } from 'react';
import { useReducedMotion } from 'motion/react';
import { Pause, Play, Volume2, VolumeX } from 'lucide-react';

const TRAILER_SRC = '/assets/trailer/closetmind_trailer.mp4';
const POSTER_SRC = '/assets/trailer/closetmind_trailer_poster.jpg';

export function TrailerShowcase({
  variant = 'desktop',
}: {
  variant?: 'desktop' | 'mobile';
}) {
  const prefersReduced = useReducedMotion();
  const videoRef = useRef<HTMLVideoElement>(null);

  const [videoReady, setVideoReady] = useState(false);
  const [videoError, setVideoError] = useState(false);
  const [playing, setPlaying] = useState(!prefersReduced);
  const [muted, setMuted] = useState(true);
  const [progress, setProgress] = useState(0);

  const handleTogglePlay = () => {
    const vid = videoRef.current;
    if (!vid || videoError) return;
    if (vid.paused) {
      void vid.play();
      setPlaying(true);
    } else {
      vid.pause();
      setPlaying(false);
    }
  };

  const handleToggleMute = () => {
    const vid = videoRef.current;
    if (!vid || videoError) return;
    const next = !muted;
    vid.muted = next;
    setMuted(next);
  };

  const handleTimeUpdate = () => {
    const vid = videoRef.current;
    if (!vid || !Number.isFinite(vid.duration) || vid.duration <= 0) return;
    setProgress(Math.min(100, Math.max(0, (vid.currentTime / vid.duration) * 100)));
  };

  const renderScreenMedia = () => (
    <>
      {!videoError && (
        <video
          ref={videoRef}
          src={TRAILER_SRC}
          poster={POSTER_SRC}
          autoPlay={!prefersReduced}
          muted={muted}
          loop
          playsInline
          preload="auto"
          onLoadedData={() => setVideoReady(true)}
          onTimeUpdate={handleTimeUpdate}
          onError={() => {
            setVideoReady(false);
            setVideoError(true);
          }}
          className="h-[134%] w-full object-cover object-top"
        />
      )}

      {videoError && (
        <img
          src={POSTER_SRC}
          alt="Minh họa ClosetMind biến hóa trang phục trong ứng dụng"
          className="h-full w-full object-cover object-center"
        />
      )}

      {!videoError && (
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 bottom-0 h-0.5 bg-alabaster/20"
        >
          <div
            className="h-full bg-brass transition-[width] duration-150"
            style={{ width: `${progress}%` }}
          />
        </div>
      )}
    </>
  );

  if (variant === 'mobile') {
    return (
      <div className="mb-6 flex flex-col items-center lg:hidden">
        <div className="relative w-[176px] rounded-[32px] border-[6px] border-espresso bg-espresso p-1 shadow-[0_18px_40px_-18px_rgba(28,25,23,0.3)] sm:w-[192px]">
          <div
            aria-hidden="true"
            className="pointer-events-none absolute left-1/2 top-2.5 z-20 h-2.5 w-14 -translate-x-1/2 rounded-full bg-espresso"
          />
          <div className="relative aspect-[9/16] w-full overflow-hidden rounded-[24px] bg-espresso">
            {renderScreenMedia()}
          </div>
        </div>

        {!videoError && videoReady && (
          <div className="mt-3 flex items-center justify-center gap-2">
            <button
              type="button"
              onClick={handleToggleMute}
              aria-label={muted ? 'Bật tiếng video' : 'Tắt tiếng video'}
              className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-stone cursor-pointer"
            >
              {muted ? (
                <VolumeX className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Volume2 className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{muted ? 'Bật tiếng' : 'Tắt tiếng'}</span>
            </button>

            <button
              type="button"
              onClick={handleTogglePlay}
              aria-label={playing ? 'Tạm dừng video' : 'Phát video'}
              className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-sand bg-surface px-3.5 text-xs font-medium text-ink transition-colors hover:bg-stone cursor-pointer"
            >
              {playing ? (
                <Pause className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Play className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{playing ? 'Tạm dừng' : 'Phát'}</span>
            </button>
          </div>
        )}
      </div>
    );
  }

  return (
    <aside
      aria-label="Giới thiệu ClosetMind"
      className="hidden border-r border-champagne/10 bg-studio px-8 py-8 text-alabaster lg:relative lg:flex lg:h-screen lg:flex-col lg:items-center lg:justify-center lg:overflow-hidden xl:px-12"
    >
      {/* Warm Directional Studio Spotlight & Architectural Hairline Frame */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_64%_54%_at_50%_42%,rgba(232,223,209,0.13)_0%,rgba(198,125,75,0.08)_42%,rgba(22,20,18,0)_76%)]"
      />
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-8 rounded-[24px] border border-champagne/10"
      />

      {/* Compact Smartphone Mockup (9:16) */}
      <div className="relative z-10 w-[260px] rounded-[42px] border-[8px] border-[#26221e] bg-[#0f0d0c] p-1.5 shadow-[0_32px_72px_-20px_rgba(0,0,0,0.75)] ring-1 ring-champagne/15 xl:w-[284px]">
        <div
          aria-hidden="true"
          className="pointer-events-none absolute left-1/2 top-3.5 z-20 h-3.5 w-20 -translate-x-1/2 rounded-full bg-[#0f0d0c]"
        />
        <div className="relative aspect-[9/16] w-full overflow-hidden rounded-[32px] bg-[#0f0d0c]">
          {renderScreenMedia()}
        </div>
      </div>

      {/* Editorial Quote & Minimal Controls Below Phone */}
      <div className="relative z-10 mt-6 max-w-sm text-center">
        <p className="m-0 font-serif text-xl leading-snug text-alabaster xl:text-2xl">
          Mỗi bộ đồ đẹp đều bắt đầu từ một tủ đồ được sắp gọn.
        </p>
        <p className="m-0 mt-2 text-xs text-champagne/70 xl:text-sm">
          Phối đồ theo thời tiết, thử đồ AI và đồng bộ trên mọi thiết bị.
        </p>

        {!videoError && videoReady && (
          <div className="mt-4 flex items-center justify-center gap-2.5">
            <button
              type="button"
              onClick={handleToggleMute}
              aria-label={muted ? 'Bật tiếng video' : 'Tắt tiếng video'}
              className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-champagne/20 bg-studio-elevated/85 px-4 text-xs font-medium text-champagne transition-colors hover:border-champagne/40 hover:text-alabaster cursor-pointer"
            >
              {muted ? (
                <VolumeX className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Volume2 className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{muted ? 'Bật tiếng' : 'Tắt tiếng'}</span>
            </button>

            <button
              type="button"
              onClick={handleTogglePlay}
              aria-label={playing ? 'Tạm dừng video' : 'Phát video'}
              className="inline-flex min-h-[44px] items-center gap-1.5 rounded-full border border-champagne/20 bg-studio-elevated/85 px-4 text-xs font-medium text-champagne transition-colors hover:border-champagne/40 hover:text-alabaster cursor-pointer"
            >
              {playing ? (
                <Pause className="h-3.5 w-3.5" aria-hidden="true" />
              ) : (
                <Play className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>{playing ? 'Tạm dừng' : 'Phát'}</span>
            </button>
          </div>
        )}
      </div>
    </aside>
  );
}
