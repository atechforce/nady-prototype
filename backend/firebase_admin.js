
const { initializeApp, getApps, cert } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const path = require("path");

const serviceAccountJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
const serviceAccountPath = process.env.FIREBASE_SERVICE_ACCOUNT_PATH;

let serviceAccount;
if (serviceAccountJson) {
    serviceAccount = JSON.parse(serviceAccountJson);
} else if (serviceAccountPath) {
    const resolvedPath = path.resolve(serviceAccountPath);
    serviceAccount = require(resolvedPath);
} else {
    throw new Error(
        "FIREBASE_SERVICE_ACCOUNT_JSON atau FIREBASE_SERVICE_ACCOUNT_PATH belum diatur di .env"
    );
}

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
