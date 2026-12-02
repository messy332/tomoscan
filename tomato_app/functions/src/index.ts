import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";

initializeApp();

const REGION = "asia-southeast1";
const auth = getAuth();

function requireAdmin(request: CallableRequest<unknown>): void {
  if (!request.auth || request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "An administrator account is required.");
  }
}

function getString(
  data: Record<string, unknown>,
  key: string,
  maximumLength: number,
): string {
  const value = data[key];
  if (typeof value !== "string" || value.trim().length === 0 || value.length > maximumLength) {
    throw new HttpsError("invalid-argument", `Invalid ${key}.`);
  }
  return value.trim();
}

function getRole(value: unknown): "admin" | "user" {
  if (value !== "admin" && value !== "user") {
    throw new HttpsError("invalid-argument", "Role must be admin or user.");
  }
  return value;
}

export const adminListUsers = onCall({ region: REGION }, async (request) => {
  requireAdmin(request);
  const result = await auth.listUsers(1000);
  return {
    users: result.users.map((user) => ({
      uid: user.uid,
      email: user.email ?? "",
      displayName: user.displayName ?? "User",
      role: user.customClaims?.admin === true ? "admin" : "user",
    })),
  };
});

export const adminCreateUser = onCall({ region: REGION }, async (request) => {
  requireAdmin(request);
  const data = request.data as Record<string, unknown>;
  const email = getString(data, "email", 254);
  const password = getString(data, "password", 128);
  const displayName = getString(data, "displayName", 100);
  const role = getRole(data.role);

  if (password.length < 8) {
    throw new HttpsError("invalid-argument", "Password must be at least 8 characters.");
  }

  const user = await auth.createUser({ email, password, displayName });
  try {
    await auth.setCustomUserClaims(user.uid, { admin: role === "admin" });
  } catch (error) {
    await auth.deleteUser(user.uid);
    throw error;
  }
  return { uid: user.uid };
});

export const adminSetUserRole = onCall({ region: REGION }, async (request) => {
  requireAdmin(request);
  const data = request.data as Record<string, unknown>;
  const uid = getString(data, "uid", 128);
  const role = getRole(data.role);

  if (uid === request.auth?.uid) {
    throw new HttpsError("failed-precondition", "You cannot change your own role.");
  }

  const user = await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, {
    ...user.customClaims,
    admin: role === "admin",
  });
  return { uid, role };
});

export const adminDeleteUser = onCall({ region: REGION }, async (request) => {
  requireAdmin(request);
  const data = request.data as Record<string, unknown>;
  const uid = getString(data, "uid", 128);

  if (uid === request.auth?.uid) {
    throw new HttpsError("failed-precondition", "You cannot delete your own account.");
  }

  await auth.deleteUser(uid);
  return { uid };
});
