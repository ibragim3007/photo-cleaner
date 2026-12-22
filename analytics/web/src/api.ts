export type User = { login: string; role: "ADMIN" };

export class ApiError extends Error {
  constructor(readonly status: number) {
    super(`API answered ${status}`);
  }
}

async function request(path: string, init?: RequestInit): Promise<Response> {
  const response = await fetch(`/api${path}`, init);
  if (!response.ok) throw new ApiError(response.status);
  return response;
}

export async function get<T>(path: string): Promise<T> {
  return (await request(path)).json();
}

/** The signed-in user, or `null`. */
export async function fetchMe(): Promise<User | null> {
  try {
    return await get<User>("/auth/me");
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) return null;
    throw error;
  }
}

export async function signIn(login: string, password: string): Promise<User> {
  const response = await request("/auth/login", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ login, password }),
  });
  return response.json();
}

export async function signOut(): Promise<void> {
  await request("/auth/logout", { method: "POST" });
}
