
require("dotenv").config();

const express = require("express");
const cors = require("cors");

const { generateChatResponse } = require("./services/gemini_service");
const {
    sendPushNotification,
    registerPartnerFcmToken,
    unregisterPartnerFcmToken,
    sendEmergencyAlertToActiveContacts,
    getPartnerAlerts,
    respondToEmergencyAlert,
    getPatientLatestAlertStatus,
} = require("./services/fcm_service");

const {
    createInvitation,
    getPartnerInvitations,
    respondToInvitation,
} = require("./services/emergency_contact_service");

const {
    verifyFirebaseToken,
} = require("./middleware/auth_middleware");

const app = express();
const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json({ limit: "20kb" }));

app.use((req, res, next) => {
    console.log("REQUEST MASUK:", req.method, req.originalUrl);
    next();
});

// Pemeriksaan server
app.get("/", (req, res) => {
    res.json({
        success: true,
        message: "NaDy Backend API is running",
    });
});

// Endpoint chatbot
app.post("/api/chat", async (req, res) => {
    try {
        const { message, history = [] } = req.body;

        if (typeof message !== "string" || !message.trim()) {
            return res.status(400).json({
                success: false,
                message: "Pesan tidak boleh kosong.",
            });
        }

        if (
            !Array.isArray(history) ||
            history.length > 10 ||
            history.some(
                (item) =>
                    !item ||
                    !["user", "model"].includes(item.role) ||
                    typeof item.text !== "string"
            )
        ) {
            return res.status(400).json({
                success: false,
                message: "Format riwayat percakapan tidak valid.",
            });
        }

        const reply = await generateChatResponse(
            message.trim(),
            history
        );

        return res.json({
            success: true,
            reply,
        });
    } catch (error) {
        console.error("Gemini Error:", error.message);

        return res.status(500).json({
            success: false,
            message: "NaDy sedang mengalami gangguan. Coba lagi nanti.",
        });
    }
});

// ======================================
// PATIENT - MENGIRIM UNDANGAN PARTNER
// ======================================
app.post(
    "/api/emergency-contacts/invitations",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const {
                partnerEmail,
                name,
                relation,
                phone,
            } = req.body;

            if (
                typeof partnerEmail !== "string" ||
                typeof name !== "string" ||
                typeof relation !== "string" ||
                typeof phone !== "string"
            ) {
                return res.status(400).json({
                    success: false,
                    message: "Data undangan tidak lengkap atau tidak valid.",
                });
            }

            const result = await createInvitation({
                patientUid: req.user.uid,
                partnerEmail,
                name,
                relation,
                phone,
            });

            return res.status(201).json(result);
        } catch (error) {
            console.error("Create Invitation Error:", error.message);

            return res.status(400).json({
                success: false,
                message: error.message || "Gagal membuat undangan.",
            });
        }
    }
);

// ======================================
// PARTNER - MELIHAT UNDANGAN MASUK
// ======================================
app.get(
    "/api/emergency-contacts/invitations",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const invitations = await getPartnerInvitations(
                req.user.uid
            );

            return res.status(200).json({
                success: true,
                invitations,
            });
        } catch (error) {
            console.error("Get Invitations Error:", error.message);

            return res.status(500).json({
                success: false,
                message: "Gagal mengambil daftar undangan.",
            });
        }
    }
);

// ======================================
// PARTNER - MENERIMA / MENOLAK UNDANGAN
// ======================================
app.patch(
    "/api/emergency-contacts/invitations/:invitationId",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { response } = req.body;
            const { invitationId } = req.params;

            if (
                typeof invitationId !== "string" ||
                !invitationId.trim() ||
                !["accepted", "rejected"].includes(response)
            ) {
                return res.status(400).json({
                    success: false,
                    message: "ID undangan atau respons tidak valid.",
                });
            }

            const result = await respondToInvitation({
                invitationId,
                partnerUid: req.user.uid,
                response,
            });

            return res.status(result.success ? 200 : 410).json(result);
        } catch (error) {
            console.error("Respond Invitation Error:", error.message);

            return res.status(400).json({
                success: false,
                message: error.message || "Gagal memproses undangan.",
            });
        }
    }
);

// ======================================
// PARTNER - REGISTRASI & HAPUS FCM TOKEN
// ======================================
app.post(
    "/api/fcm/token",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { token } = req.body;

            const result = await registerPartnerFcmToken({
                uid: req.user.uid,
                token,
            });

            return res.status(200).json(result);
        } catch (error) {
            console.error("Register FCM Token Error:", error.message);

            return res.status(error.statusCode || 500).json({
                success: false,
                message: error.message || "Gagal menyimpan FCM token.",
            });
        }
    }
);

app.delete(
    "/api/fcm/token",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { token } = req.body;

            const result = await unregisterPartnerFcmToken({
                uid: req.user.uid,
                token,
            });

            return res.status(200).json(result);
        } catch (error) {
            console.error("Unregister FCM Token Error:", error.message);

            return res.status(error.statusCode || 500).json({
                success: false,
                message: error.message || "Gagal menghapus FCM token.",
            });
        }
    }
);

// ======================================
// PATIENT - PICU PERINGATAN DARURAT FCM
// ======================================
app.post(
    "/api/alerts/trigger",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { score } = req.body ?? {};

            const result = await sendEmergencyAlertToActiveContacts({
                patientUid: req.user.uid,
                score,
            });

            return res.status(200).json(result);
        } catch (error) {
            console.error("Trigger Emergency Alert Error:", error.message);

            return res.status(error.statusCode || 500).json({
                success: false,
                message:
                    error.message ||
                    "Gagal mengirim peringatan darurat ke kontak aktif.",
            });
        }
    }
);

app.get(
    "/api/alerts/partner",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const alerts = await getPartnerAlerts(req.user.uid);
            return res.status(200).json({
                success: true,
                alerts,
            });
        } catch (error) {
            console.error("Get Partner Alerts Error:", error.message);
            return res.status(error.statusCode || 500).json({
                success: false,
                message:
                    error.message ||
                    "Gagal mengambil riwayat peringatan Partner.",
            });
        }
    }
);

app.post(
    "/api/alerts/:alertId/respond",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { responseType } = req.body ?? {};
            const { alertId } = req.params;

            const result = await respondToEmergencyAlert({
                alertId,
                partnerUid: req.user.uid,
                responseType,
            });

            return res.status(200).json(result);
        } catch (error) {
            console.error("Respond Alert Error:", error.message);
            return res.status(error.statusCode || 500).json({
                success: false,
                message:
                    error.message ||
                    "Gagal menyimpan respons peringatan.",
            });
        }
    }
);

app.get(
    "/api/alerts/patient/:alertId",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const status = await getPatientLatestAlertStatus(
                req.user.uid,
                req.params.alertId
            );

            return res.status(200).json({
                success: true,
                status,
            });
        } catch (error) {
            console.error("Get Patient Alert Status Error:", error.message);
            return res.status(error.statusCode || 500).json({
                success: false,
                message:
                    error.message ||
                    "Gagal memeriksa status respons Partner.",
            });
        }
    }
);

// ======================================
// ENDPOINT TEST PUSH NOTIFICATION FCM
// ======================================
app.post("/api/notifications/send", async (req, res) => {
    if (process.env.NODE_ENV !== "development") {
        return res.status(403).json({
            success: false,
            message: "Endpoint hanya tersedia dalam mode development.",
        });
    }

    try {
        const { token, title, body, data = {} } = req.body;

        if (
            typeof token !== "string" ||
            !token.trim() ||
            typeof title !== "string" ||
            !title.trim() ||
            typeof body !== "string" ||
            !body.trim()
        ) {
            return res.status(400).json({
                success: false,
                message: "Token, title, dan body wajib diisi dengan benar.",
            });
        }

        if (
            typeof data !== "object" ||
            data === null ||
            Array.isArray(data)
        ) {
            return res.status(400).json({
                success: false,
                message: "Format data notifikasi tidak valid.",
            });
        }

        const result = await sendPushNotification({
            token: token.trim(),
            title: title.trim(),
            body: body.trim(),
            data,
        });

        return res.status(200).json(result);
    } catch (error) {
        console.error("FCM Error:", error.message);

        return res.status(500).json({
            success: false,
            message: "Gagal mengirim push notification.",
        });
    }
});


// Pemeriksaan daftar route Express
const registeredRoutes = app.router.stack
    .filter((layer) => layer.route)
    .map((layer) => ({
        path: layer.route.path,
        methods: Object.keys(layer.route.methods),
    }));

console.log("Daftar route NaDy:", registeredRoutes);

// Menjalankan server
app.listen(PORT, "0.0.0.0", () => {
    console.log(`NaDy Backend berjalan di port ${PORT}`);
});

