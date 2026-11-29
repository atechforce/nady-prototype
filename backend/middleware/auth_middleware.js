
const { auth } = require("../firebase_admin");

async function verifyFirebaseToken(req, res, next) {
    try {
        const authorization = req.headers.authorization;

        if (!authorization || !authorization.startsWith("Bearer ")) {
            return res.status(401).json({
                success: false,
                message: "Token autentikasi tidak ditemukan.",
            });
        }

        const token = authorization.split(" ")[1];

        const decodedToken = await auth.verifyIdToken(token);

        req.user = {
            uid: decodedToken.uid,
            email: decodedToken.email || "",
        };

        next();
    } catch (error) {
        console.error("Firebase Authentication Error:", error.message);

        return res.status(401).json({
            success: false,
            message: "Autentikasi gagal. Silakan login kembali.",
        });
    }
}

module.exports = {
    verifyFirebaseToken,
};
