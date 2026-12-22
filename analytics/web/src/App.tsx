import { useEffect, useState } from "react";
import { fetchMe, signOut, type User } from "./api";
import { LoginPage } from "./LoginPage";

const retryDelay = 2_000;

export function App() {
  // `undefined` until the server says who is signed in.
  const [user, setUser] = useState<User | null>();
  const [isOffline, setIsOffline] = useState(false);

  useEffect(() => {
    let isActive = true;
    let retry: ReturnType<typeof setTimeout>;

    async function load() {
      try {
        const me = await fetchMe();
        if (isActive) setUser(me);
      } catch {
        if (!isActive) return;
        setIsOffline(true);
        retry = setTimeout(load, retryDelay);
      }
    }

    load();
    return () => {
      isActive = false;
      clearTimeout(retry);
    };
  }, []);

  if (user === undefined) {
    return (
      <p className="splash" role="status">
        {isOffline ? "Сервер недоступен, пробуем ещё раз…" : "Загрузка…"}
      </p>
    );
  }
  if (user === null) return <LoginPage onSignIn={setUser} />;
  return <Dashboard user={user} onSignOut={() => setUser(null)} />;
}

function Dashboard({ user, onSignOut }: { user: User; onSignOut: () => void }) {
  const [hasFailed, setHasFailed] = useState(false);

  async function leave() {
    setHasFailed(false);
    try {
      await signOut();
      onSignOut();
    } catch {
      setHasFailed(true);
    }
  }

  return (
    <>
      <header className="topbar">
        <h1>Аналитика</h1>
        <span className="user">{user.login}</span>
        <button type="button" onClick={leave}>
          Выйти
        </button>
      </header>
      <main className="page">
        {hasFailed && (
          <p className="error" role="alert">
            Не получилось выйти. Попробуйте ещё раз
          </p>
        )}
        <p className="empty">Данных пока нет</p>
      </main>
    </>
  );
}
