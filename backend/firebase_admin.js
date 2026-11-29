
const { initializeApp, getApps, cert } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const path = require("path");

const serviceAccountPath = process.env.FIREBASE_SERVICE_ACCOUNT_PATH;

if (!serviceAccountPath) {
    throw new Error(
        "FIREBASE_SERVICE_ACCOUNT_PATH belum diatur di .env"
    );
}

const resolvedPath = path.resolve(serviceAccountPath);
const serviceAccount = require(resolvedPath);

const app = getApps().length === 0
    ? initializeApp({
        credential: cert(serviceAccount),
    })
    : getApps()[0];

// Firebase services
const messaging = getMessaging(app);
const auth = getAuth(app);
const db = getFirestore(app);

module.exports = {
    app,
    messaging,
    auth,
    db,
};
