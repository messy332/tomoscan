const { cert, initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const path = require("path");

async function main() {
  const uid = process.argv[2];
  const keyArg = process.argv[3];

  if (!uid || !keyArg) {
    throw new Error(
      "Usage: npm run set-admin -- <firebase-auth-uid> <path-to-service-account-key.json>"
    );
  }

  const keyPath = path.resolve(keyArg);

  initializeApp({
    credential: cert(keyPath),
    projectId: process.env.GCLOUD_PROJECT || "tomoscan-3ce6e",
  });

  const auth = getAuth();
  const user = await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, {
    ...user.customClaims,
    admin: true,
  });
  console.log(`Administrator claim assigned to ${user.email} (${uid}).`);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
