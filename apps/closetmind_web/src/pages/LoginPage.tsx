import { useEffect, useState, type FormEvent } from 'react';
import { Link, useLocation, useNavigate } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { ArrowLeft, Eye, EyeOff, Loader2 } from 'lucide-react';
import { useAuth } from '../auth/AuthContext';
import { TrailerShowcase } from '../components/auth/TrailerShowcase';
import { BlurFade, ShimmerCta } from '../components/motion/AtelierMotion';

function GoogleMark() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
      <path
        fill="#4285F4"
        d="M22 12.2c0-.7-.1-1.4-.2-2H12v3.8h5.6a4.8 4.8 0 0 1-2.1 3.1v2.6h3.4c2-1.8 3.1-4.5 3.1-7.5z"
      />
      <path
        fill="#34A853"
        d="M12 22c2.8 0 5.1-.9 6.8-2.5l-3.3-2.6c-.9.6-2.1 1-3.5 1-2.7 0-5-1.8-5.8-4.3H2.8v2.7A10 10 0 0 0 12 22z"
      />
      <path
        fill="#FBBC05"
        d="M6.2 13.6a6 6 0 0 1 0-3.8V7.1H2.8a10 10 0 0 0 0 9.2l3.4-2.7z"
      />
      <path
        fill="#EA4335"
        d="M12 6c1.5 0 2.9.5 4 1.6l3-3A10 10 0 0 0 2.8 7.1l3.4 2.7C7 7.8 9.3 6 12 6z"
      />
    </svg>
  );
}

const INPUT_CLASS =
  'mt-1.5 min-h-[44px] w-full rounded-xl border border-sand bg-alabaster px-3.5 text-[15px] text-ink placeholder:text-umber/70 transition-[border-color,box-shadow,background-color] duration-150 hover:border-umber/45 focus:border-terra-ink focus:bg-surface focus:outline-none focus:ring-2 focus:ring-terra/15';

export function LoginPage() {
  const { user, loading, configured, signInWithGoogle, signInWithEmail, registerWithEmail } =
    useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const prefersReduced = useReducedMotion();
  const rawFrom = (location.state as { from?: unknown } | null)?.from;
  const redirectTo =
    typeof rawFrom === 'string' && /^\/(?!\/)/.test(rawFrom) ? rawFrom : '/app/closet';

  const [mode, setMode] = useState<'login' | 'register'>('login');
  const [displayName, setDisplayName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!loading && user) {
      navigate(redirectTo, { replace: true });
    }
  }, [loading, user, navigate, redirectTo]);

  const handleGoogleSignIn = async () => {
    setError(null);
    setSubmitting(true);
    try {
      await signInWithGoogle();
      navigate(redirectTo, { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Đăng nhập Google thất bại.');
    } finally {
      setSubmitting(false);
    }
  };

  const handleEmailSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!email.trim() || !password) {
      setError('Vui lòng nhập đầy đủ email và mật khẩu.');
      return;
    }
    setSubmitting(true);
    try {
      if (mode === 'login') {
        await signInWithEmail(email, password);
      } else {
        await registerWithEmail(email, password, displayName);
      }
      navigate(redirectTo, { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Xác thực tài khoản thất bại.');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="grid min-h-screen bg-alabaster text-ink lg:h-screen lg:overflow-hidden lg:grid-cols-2">
      <TrailerShowcase variant="desktop" />

      <main className="flex flex-col justify-center overflow-y-auto px-5 py-6 sm:px-8 sm:py-8 lg:px-12">
        <div className="mx-auto w-full max-w-[440px]">
          <div className="mb-5 flex items-center justify-between lg:hidden">
            <Link to="/" className="font-serif text-2xl text-ink no-underline">
              ClosetMind
            </Link>
            <Link
              to="/"
              className="inline-flex min-h-[44px] items-center gap-1.5 text-sm text-umber no-underline hover:text-ink"
            >
              <ArrowLeft className="h-4 w-4" aria-hidden="true" />
              Trang chủ
            </Link>
          </div>

          <TrailerShowcase variant="mobile" />

          <BlurFade>
            <div className="rounded-[24px] border border-sand bg-surface p-7 sm:p-10">
              <div className="hidden items-center justify-between lg:flex">
                <Link to="/" className="font-serif text-2xl text-ink no-underline">
                  ClosetMind
                </Link>
                <span className="text-xs font-medium tracking-[0.04em] text-terra-ink">
                  Đồng bộ Web &amp; Android
                </span>
              </div>

              <h1 className="m-0 text-3xl text-ink sm:text-4xl lg:mt-8">
                {mode === 'login' ? 'Chào mừng trở lại' : 'Tạo tài khoản mới'}
              </h1>
              <p className="m-0 mt-2 text-sm text-umber">
                Đăng nhập để mở tủ đồ của bạn và đồng bộ trực tiếp với ứng dụng Android.
              </p>

              {!configured && (
                <div
                  role="alert"
                  className="mt-5 rounded-2xl border border-danger/25 bg-danger-bg p-3.5 text-sm text-danger"
                >
                  Chưa tìm thấy cấu hình kết nối tài khoản trong môi trường hiện tại.
                </div>
              )}

              {error && (
                <div
                  role="alert"
                  className="mt-5 rounded-2xl border border-danger/25 bg-danger-bg p-3.5 text-sm text-danger"
                >
                  {error}
                </div>
              )}

              <button
                type="button"
                onClick={handleGoogleSignIn}
                disabled={submitting || !configured}
                className="btn-secondary mt-7 h-12 w-full justify-center text-sm font-medium"
              >
                {submitting ? (
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" />
                ) : (
                  <GoogleMark />
                )}
                Tiếp tục với Google
              </button>

              <div className="my-6 flex items-center gap-4 text-xs text-umber">
                <span className="h-px flex-1 bg-sand" aria-hidden="true" />
                <span>hoặc dùng email</span>
                <span className="h-px flex-1 bg-sand" aria-hidden="true" />
              </div>

              <form onSubmit={handleEmailSubmit} className="space-y-4">
                <AnimatePresence initial={false}>
                  {mode === 'register' && (
                    <motion.div
                      key="display-name-field"
                      initial={prefersReduced ? false : { opacity: 0, height: 0 }}
                      animate={{ opacity: 1, height: 'auto' }}
                      exit={prefersReduced ? undefined : { opacity: 0, height: 0 }}
                      transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
                      className="overflow-hidden"
                    >
                      <label htmlFor="displayName" className="block text-xs font-medium text-umber">
                        Tên hiển thị
                      </label>
                      <input
                        id="displayName"
                        type="text"
                        value={displayName}
                        onChange={(e) => setDisplayName(e.target.value)}
                        placeholder="Ví dụ: Minh Anh"
                        className={INPUT_CLASS}
                      />
                    </motion.div>
                  )}
                </AnimatePresence>

                <div>
                  <label htmlFor="email" className="block text-xs font-medium text-umber">
                    Email
                  </label>
                  <input
                    id="email"
                    name="email"
                    type="email"
                    autoComplete="email"
                    spellCheck={false}
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    placeholder="ban@example.com"
                    className={INPUT_CLASS}
                  />
                </div>

                <div>
                  <label htmlFor="password" className="block text-xs font-medium text-umber">
                    Mật khẩu
                  </label>
                  <div className="relative mt-1.5">
                    <input
                      id="password"
                      type={showPassword ? 'text' : 'password'}
                      autoComplete={mode === 'login' ? 'current-password' : 'new-password'}
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      placeholder="Tối thiểu 6 ký tự"
                      className="min-h-[44px] w-full rounded-xl border border-sand bg-alabaster pl-3.5 pr-12 text-[15px] text-ink placeholder:text-umber/70 transition-[border-color,box-shadow,background-color] duration-150 hover:border-umber/45 focus:border-terra-ink focus:bg-surface focus:outline-none focus:ring-2 focus:ring-terra/15"
                    />
                    <button
                      type="button"
                      onClick={() => setShowPassword((prev) => !prev)}
                      aria-label={showPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu'}
                      className="absolute right-1 top-1/2 flex h-10 w-10 -translate-y-1/2 items-center justify-center rounded-lg text-umber transition-colors hover:bg-stone hover:text-ink cursor-pointer"
                    >
                      {showPassword ? (
                        <EyeOff className="h-4 w-4" aria-hidden="true" />
                      ) : (
                        <Eye className="h-4 w-4" aria-hidden="true" />
                      )}
                    </button>
                  </div>
                </div>

                <ShimmerCta
                  type="submit"
                  disabled={submitting || !configured}
                  className="mt-2 h-12 w-full"
                >
                  {submitting ? <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" /> : null}
                  {mode === 'login' ? 'Đăng nhập' : 'Tạo tài khoản'}
                </ShimmerCta>
              </form>

              <p className="m-0 mt-6 text-center text-sm text-umber">
                {mode === 'login' ? 'Chưa có tài khoản?' : 'Đã có tài khoản?'}{' '}
                <button
                  type="button"
                  onClick={() => {
                    setMode((prev) => (prev === 'login' ? 'register' : 'login'));
                    setError(null);
                  }}
                  className="font-medium text-ink underline underline-offset-4 cursor-pointer bg-transparent border-0 p-0"
                >
                  {mode === 'login' ? 'Tạo tài khoản mới' : 'Đăng nhập ngay'}
                </button>
              </p>

              <Link
                to="/"
                className="mt-5 hidden items-center justify-center gap-1.5 text-xs text-umber no-underline hover:text-ink lg:flex"
              >
                <ArrowLeft className="h-3.5 w-3.5" aria-hidden="true" />
                Quay lại trang chủ
              </Link>
            </div>
          </BlurFade>
        </div>
      </main>
    </div>
  );
}
