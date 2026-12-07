import type { ReactNode } from 'react';
import { BrowserRouter, Navigate, Route, Routes, useLocation, useSearchParams } from 'react-router-dom';
import { AuthProvider, useAuth } from './auth/AuthContext';
import { AppShell } from './components/app/AppShell';
import { buildPreviewFittingRoomFixture } from './data/fittingRoomModels';
import { buildSampleGarments } from './data/sampleGarments';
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

export function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <Routes>
          <Route path="/" element={<LandingPage />} />
          <Route path="/login" element={<LoginPage />} />
          <Route
            path="/app/closet"
            element={
              <ProtectedRoute>
                <AppShell>
                  <ClosetPage />
                </AppShell>
              </ProtectedRoute>
            }
          />
          <Route
            path="/app/planner"
            element={
              <ProtectedRoute>
                <AppShell>
                  <PlannerPage />
                </AppShell>
              </ProtectedRoute>
            }
          />
          <Route
            path="/app/try-on"
            element={
              <ProtectedRoute>
                <AppShell>
                  <TryOnPage />
                </AppShell>
              </ProtectedRoute>
            }
          />
          <Route
            path="/app/rooms"
            element={
              <ProtectedRoute>
                <AppShell>
                  <FittingRoomPage />
                </AppShell>
              </ProtectedRoute>
            }
          />
          <Route
            path="/app/rooms/:roomCode"
            element={
              <ProtectedRoute>
                <AppShell>
                  <FittingRoomPage />
                </AppShell>
              </ProtectedRoute>
            }
          />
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
              <Route
                path="/dev/planner-preview"
                element={
                  <AppShell>
                    <PlannerPage
                      preview={{
                        initialItems: buildSampleGarments(),
                        initialPlan: buildPreviewWeeklyPlan(buildSampleGarments()),
                        greetingNameOverride: 'Minh Anh',
                      }}
                    />
                  </AppShell>
                }
              />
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
      </BrowserRouter>
    </AuthProvider>
  );
}

export default App;
