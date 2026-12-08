import { useEffect, type ReactNode } from 'react';
import { BrowserRouter, Navigate, Route, Routes, useLocation, useSearchParams } from 'react-router-dom';
import { AnimatePresence, motion, useReducedMotion } from 'motion/react';
import { AuthProvider, useAuth } from './auth/AuthContext';
import { AppShell } from './components/app/AppShell';
import { buildPreviewFittingRoomFixture } from './data/fittingRoomModels';
import { recomputePackingStats, type TravelPackingPlan } from './data/packingModels';
import { buildSampleGarments, type GarmentItem } from './data/sampleGarments';
import { buildPreviewWeeklyPlan } from './lib/plannerService';
import { AdminPage } from './pages/AdminPage';
import { ClosetPage } from './pages/ClosetPage';
import { FittingRoomPage } from './pages/FittingRoomPage';
import { LandingPage } from './pages/LandingPage';
import { LoginPage } from './pages/LoginPage';
import { PlannerPage } from './pages/PlannerPage';
import { TryOnPage } from './pages/TryOnPage';

function ProtectedRoute({ children }: { children: ReactNode }) {
  const { user, loading } = useAuth();
  const location = useLocation();

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-alabaster text-ink">
        <p className="text-sm text-umber">Đang kiểm tra phiên đăng nhập…</p>
      </div>
    );
  }

  if (!user) {
    return <Navigate to="/login" state={{ from: location.pathname }} replace />;
  }

  return <>{children}</>;
}

function AdminPreviewRoute() {
  const [searchParams] = useSearchParams();
  const rawState = searchParams.get('state');
  const state =
    rawState === 'empty' || rawState === 'forbidden' ? rawState : 'normal';
  return (
    <AdminPage
      preview={{
        state,
        emailOverride: 'admin@closetmind.vn',
        displayNameOverride: 'Quản trị',
      }}
    />
  );
}

function buildPreviewTravelPlan(samples: GarmentItem[]): TravelPackingPlan {
  const byId = new Map<string, GarmentItem>(samples.map((g) => [g.id, g]));
  const previewWeek = buildPreviewWeeklyPlan(samples, {
    dayCount: 4,
    occasion: 'casual',
  });
  const stats = recomputePackingStats(previewWeek.days, [], byId);
  return {
    destination: 'Đà Lạt',
    country: 'Việt Nam',
    latitude: 11.94,
    longitude: 108.45,
    vibeSummary:
      'Đà Lạt se lạnh dịu mát, nắng nhẹ ban ngày và sương mỏng chiều tối — rất hợp phối nhiều lớp áo len, sơ mi và áo khoác dáng dài.',
    dressEtiquette: 'Mang thêm áo khoác mỏng hoặc cardigan cho buổi tối dưới 18°C.',
    usedLiveSearch: true,
    sources: [
      { title: 'Cẩm nang thời tiết Đà Lạt', url: 'https://open-meteo.com' },
    ],
    concepts: ['Cà phê gỗ Vintage', 'Thành thị tối giản'],
    userNeeds: 'Gọn nhẹ 1 vali xách tay, ưu tiên tông ấm chụp ảnh đẹp',
    days: previewWeek.days,
    packedItemIds: stats.packedItemIds,
    checkedItemIds: stats.packedItemIds.slice(0, 2),
    totalOutfitSlots: stats.totalOutfitSlots,
    savedItemCount: stats.savedItemCount,
    packingMode: 'balanced',
    travelProfile: null,
    packingTips: [
      'Cuộn tròn áo len & áo khoác mỏng ở hàng trước để giữ phom.',
      'Ưu tiên 1 đôi giày đi bộ êm cho cả 4 ngày dạo phố.',
    ],
    agentSteps: [
      {
        toolName: 'search_destination_context',
        titleVi: 'Tra cứu địa danh & bối cảnh',
        summaryVi: 'Đã xác định Đà Lạt (Việt Nam) với phong cách cà phê gỗ se lạnh.',
        status: 'ok',
        latencyMs: 310,
      },
      {
        toolName: 'get_weather_forecast',
        titleVi: 'Lấy dự báo thời tiết 4 ngày',
        summaryVi: 'Nhiệt độ 15–24°C, sáng nắng nhẹ, chiều tối se lạnh.',
        status: 'ok',
        latencyMs: 185,
      },
      {
        toolName: 'filter_wardrobe_for_trip',
        titleVi: 'Lọc tủ đồ theo concept & thời tiết',
        summaryVi: 'Chọn các món tông be, nâu, xanh rêu dễ phối lớp.',
        status: 'cached',
        latencyMs: 42,
      },
      {
        toolName: 'compose_travel_capsule',
        titleVi: 'Gom gọn thành vali tối giản',
        summaryVi: `Gom ${stats.packedItemIds.length} món cho ${stats.totalOutfitSlots} lượt phối.`,
        status: 'ok',
        latencyMs: 540,
      },
    ],
    notice: null,
    createdAt: new Date().toISOString(),
  };
}

function PlannerPreviewRoute() {
  const [searchParams] = useSearchParams();
  const mode = searchParams.get('mode');
  const samples = buildSampleGarments();
  if (mode === 'travel-empty') {
    return (
      <AppShell>
        <PlannerPage
          preview={{
            initialItems: samples,
            initialPlan: buildPreviewWeeklyPlan(samples),
            greetingNameOverride: 'Minh Anh',
            initialMode: 'travel',
            initialTravelPlan: null,
          }}
        />
      </AppShell>
    );
  }
  if (mode === 'travel') {
    return (
      <AppShell>
        <PlannerPage
          preview={{
            initialItems: samples,
            initialPlan: buildPreviewWeeklyPlan(samples),
            greetingNameOverride: 'Minh Anh',
            initialMode: 'travel',
            initialTravelPlan: buildPreviewTravelPlan(samples),
          }}
        />
      </AppShell>
    );
  }
  return (
    <AppShell>
      <PlannerPage
        preview={{
          initialItems: samples,
          initialPlan: buildPreviewWeeklyPlan(samples),
          greetingNameOverride: 'Minh Anh',
        }}
      />
    </AppShell>
  );
}

function ScrollToTop() {
  const { pathname } = useLocation();
  useEffect(() => {
    window.scrollTo(0, 0);
  }, [pathname]);
  return null;
}

function resolveTopLevelRouteKey(pathname: string): string {
  if (pathname === '/') return 'landing';
  if (pathname.startsWith('/login')) return 'login';
  if (pathname.startsWith('/app')) return 'app';
  return pathname;
}

function AnimatedRoutes() {
  const location = useLocation();
  const prefersReduced = useReducedMotion();
  const routeKey = resolveTopLevelRouteKey(location.pathname);

  return (
    <AnimatePresence mode="wait" initial={false}>
      <motion.div
        key={routeKey}
        initial={prefersReduced ? { opacity: 0 } : { opacity: 0, y: 6 }}
        animate={{ opacity: 1, y: 0 }}
        exit={prefersReduced ? { opacity: 0 } : { opacity: 0, y: -4 }}
        transition={{ duration: prefersReduced ? 0.1 : 0.2, ease: [0.23, 1, 0.32, 1] }}
      >
        <Routes location={location}>
          <Route path="/" element={<LandingPage />} />
          <Route path="/login" element={<LoginPage />} />
          <Route
            element={
              <ProtectedRoute>
                <AppShell />
              </ProtectedRoute>
            }
          >
            <Route path="/app/closet" element={<ClosetPage />} />
            <Route path="/app/planner" element={<PlannerPage />} />
            <Route path="/app/try-on" element={<TryOnPage />} />
            <Route path="/app/rooms" element={<FittingRoomPage />} />
            <Route path="/app/rooms/:roomCode" element={<FittingRoomPage />} />
          </Route>
          <Route path="/app" element={<Navigate to="/app/closet" replace />} />
          <Route
            path="/admin"
            element={
              <ProtectedRoute>
                <AdminPage />
              </ProtectedRoute>
            }
          />
          {import.meta.env.DEV && (
            <>
              <Route path="/dev/admin-preview" element={<AdminPreviewRoute />} />
              <Route
                path="/dev/closet-preview"
                element={
                  <AppShell>
                    <ClosetPage
                      preview={{
                        initialItems: buildSampleGarments(),
                        greetingNameOverride: 'Minh Anh',
                      }}
                    />
                  </AppShell>
                }
              />
              <Route path="/dev/planner-preview" element={<PlannerPreviewRoute />} />
              <Route
                path="/dev/tryon-preview"
                element={
                  <AppShell>
                    <TryOnPage
                      preview={{
                        initialItems: buildSampleGarments(),
                        greetingNameOverride: 'Minh Anh',
                      }}
                    />
                  </AppShell>
                }
              />
              <Route
                path="/dev/room-preview"
                element={
                  <AppShell>
                    <FittingRoomPage
                      preview={buildPreviewFittingRoomFixture(buildSampleGarments())}
                    />
                  </AppShell>
                }
              />
            </>
          )}
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </motion.div>
    </AnimatePresence>
  );
}

export function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <ScrollToTop />
        <AnimatedRoutes />
      </BrowserRouter>
    </AuthProvider>
  );
}

export default App;
