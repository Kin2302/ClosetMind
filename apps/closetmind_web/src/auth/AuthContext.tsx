import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react';
import {
  createUserWithEmailAndPassword,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signInWithPopup,
  signOut as firebaseSignOut,
  updateProfile,
  type User,
} from 'firebase/auth';
import { FirebaseError } from 'firebase/app';
import {
  firebaseAuth,
  googleProvider,
  isFirebaseConfigured,
} from '../lib/firebase';

export interface AppUser {
  uid: string;
  email: string;
  displayName: string | null;
  photoUrl: string | null;
}

interface AuthContextValue {
  user: AppUser | null;
  loading: boolean;
  configured: boolean;
  signInWithGoogle: () => Promise<AppUser>;
  signInWithEmail: (email: string, password: string) => Promise<AppUser>;
  registerWithEmail: (
    email: string,
    password: string,
    displayName?: string,
  ) => Promise<AppUser>;
  signOut: () => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);

function mapUser(user: User | null): AppUser | null {
  if (!user) return null;
  return {
    uid: user.uid,
    email: user.email ?? '',
    displayName: user.displayName,
    photoUrl: user.photoURL,
  };
}

export function getGreetingName(user: AppUser | null): string {
  if (!user) return 'bạn';
  const trimmed = user.displayName?.trim();
  if (trimmed) {
    const parts = trimmed.split(/\s+/);
    return parts[parts.length - 1] || trimmed;
  }
  const local = user.email.split('@')[0]?.trim();
  return local || 'bạn';
}

function mapFirebaseAuthError(error: unknown): string {
  if (error instanceof FirebaseError) {
    switch (error.code) {
      case 'auth/popup-closed-by-user':
      case 'auth/cancelled-popup-request':
        return 'Bạn đã đóng cửa sổ đăng nhập Google.';
      case 'auth/popup-blocked':
        return 'Trình duyệt đang chặn cửa sổ bật lên. Vui lòng cho phép popup để đăng nhập Google.';
      case 'auth/invalid-email':
        return 'Địa chỉ email không hợp lệ.';
      case 'auth/user-not-found':
      case 'auth/wrong-password':
      case 'auth/invalid-credential':
        return 'Email hoặc mật khẩu chưa chính xác.';
      case 'auth/email-already-in-use':
        return 'Email này đã được đăng ký trước đó.';
      case 'auth/weak-password':
        return 'Mật khẩu cần tối thiểu 6 ký tự.';
      case 'auth/network-request-failed':
        return 'Không có kết nối mạng. Vui lòng kiểm tra lại và thử lại.';
      case 'auth/too-many-requests':
        return 'Bạn đã thử đăng nhập quá nhiều lần. Vui lòng đợi ít phút.';
      case 'auth/user-disabled':
        return 'Tài khoản này hiện đã bị tạm khóa.';
      default:
        return 'Không thể xác thực tài khoản lúc này. Vui lòng thử lại.';
    }
  }
  if (error instanceof Error && error.message) {
    return error.message;
  }
  return 'Không thể xác thực tài khoản lúc này. Vui lòng thử lại.';
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<AppUser | null>(() =>
    firebaseAuth ? mapUser(firebaseAuth.currentUser) : null,
  );
  const [loading, setLoading] = useState<boolean>(isFirebaseConfigured);

  useEffect(() => {
    if (!firebaseAuth) {
      setLoading(false);
      return;
    }
    const unsubscribe = onAuthStateChanged(firebaseAuth, (nextUser) => {
      setUser(mapUser(nextUser));
      setLoading(false);
    });
    return unsubscribe;
  }, []);

  const value = useMemo<AuthContextValue>(
    () => ({
      user,
      loading,
      configured: isFirebaseConfigured,
      async signInWithGoogle() {
        if (!firebaseAuth) {
          throw new Error('Firebase Auth chưa được cấu hình.');
        }
        try {
          const cred = await signInWithPopup(firebaseAuth, googleProvider);
          const mapped = mapUser(cred.user);
          if (!mapped) throw new Error('Đăng nhập Google không thành công.');
          return mapped;
        } catch (err) {
          throw new Error(mapFirebaseAuthError(err));
        }
      },
      async signInWithEmail(email, password) {
        if (!firebaseAuth) {
          throw new Error('Firebase Auth chưa được cấu hình.');
        }
        try {
          const cred = await signInWithEmailAndPassword(
            firebaseAuth,
            email.trim(),
            password,
          );
          const mapped = mapUser(cred.user);
          if (!mapped) throw new Error('Đăng nhập không thành công.');
          return mapped;
        } catch (err) {
          throw new Error(mapFirebaseAuthError(err));
        }
      },
      async registerWithEmail(email, password, displayName) {
        if (!firebaseAuth) {
          throw new Error('Firebase Auth chưa được cấu hình.');
        }
        try {
          const cred = await createUserWithEmailAndPassword(
            firebaseAuth,
            email.trim(),
            password,
          );
          const cleanName = displayName?.trim();
          if (cleanName) {
            await updateProfile(cred.user, { displayName: cleanName });
            await cred.user.reload();
          }
          const mapped = mapUser(firebaseAuth.currentUser ?? cred.user);
          if (!mapped) throw new Error('Không thể tạo tài khoản mới.');
          return mapped;
        } catch (err) {
          throw new Error(mapFirebaseAuthError(err));
        }
      },
      async signOut() {
        if (!firebaseAuth) return;
        await firebaseSignOut(firebaseAuth);
      },
    }),
    [user, loading],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error('useAuth phải được sử dụng bên trong AuthProvider.');
  }
  return ctx;
}
