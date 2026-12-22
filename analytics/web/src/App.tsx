import { useEffect, useState } from "react";
import { fetchMe, type User } from "./api";
import { Dashboard } from "./Dashboard";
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
