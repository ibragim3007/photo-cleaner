import { useState, type FormEvent } from "react";
import { ApiError, signIn, type User } from "./api";

function errorText(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.status === 400 || error.status === 401) return "Неверный логин или пароль";
    if (error.status === 429) return "Слишком много попыток. Попробуйте через 15 минут";
  }
  return "Сервер недоступен. Попробуйте ещё раз";
}

export function LoginPage({ onSignIn }: { onSignIn: (user: User) => void }) {
  const [error, setError] = useState<string | null>(null);
  const [isSending, setIsSending] = useState(false);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    setError(null);
    setIsSending(true);
    try {
      onSignIn(await signIn(String(form.get("login")), String(form.get("password"))));
    } catch (error) {
      setError(errorText(error));
      setIsSending(false);
    }
  }

  return (
    <main className="login">
      <form className="login-card" onSubmit={submit}>
        <h1>Аналитика</h1>
        <label>
          Логин
          <input name="login" autoComplete="username" autoCapitalize="none" spellCheck={false} required autoFocus />
        </label>
        <label>
          Пароль
          <input name="password" type="password" autoComplete="current-password" required />
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
        <button type="submit" className="primary" disabled={isSending}>
          {isSending ? "Входим…" : "Войти"}
        </button>
      </form>
    </main>
  );
}
