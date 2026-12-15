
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
    updateContact,
    setContactActive,
    setContactPriority,
    resendInvitation,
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

const CRISIS_PATTERNS = [
    /bunuh\s*diri/i,
    /akhiri\s*hidup/i,
    /menyakiti\s*diri/i,
    /melukai\s*diri/i,
    /ingin\s*mati/i,
    /pengen\s*mati/i,
    /tidak\s*ingin\s*hidup/i,
    /gak\s*mau\s*hidup/i,
    /self[\s-]*harm/i,
    /suicide/i,
];

function isCrisisMessage(text) {
    return CRISIS_PATTERNS.some((pattern) => pattern.test(text));
}

// Endpoint chatbot
app.post("/api/chat", verifyFirebaseToken, async (req, res) => {
    try {
        const { message, history = [] } = req.body;

        if (typeof message !== "string" || !message.trim()) {
            return res.status(400).json({
                success: false,
                message: "Pesan tidak boleh kosong.",
            });
        }

        if (isCrisisMessage(message)) {
            return res.json({
                success: true,
                isCrisis: true,
                reply:
                    "Aku mendengar kamu sedang berada dalam kondisi yang sangat berat, dan keselamatanmu adalah yang paling penting saat ini. Kamu tidak sendirian.\n\n" +
                    "Tolong segera hubungi bantuan profesional atau orang terdekat yang kamu percaya:\n" +
                    "• Layanan Darurat Nasional: 112\n" +
                    "• Layanan Kesehatan / Kemenkes (SEJIWA / Halo Kemenkes): 119 ext. 8 atau 1500-567\n" +
                    "• Hubungi keluarga, sahabat, atau kontak daruratmu di menu Kontak.\n\n" +
                    "Jika kamu merasa tidak aman sekarang, segera dekati orang terdekat atau pergi ke IGD rumah sakit terdekat.",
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

app.patch(
    "/api/emergency-contacts/:contactId",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const result = await updateContact({
                patientUid: req.user.uid,
                contactId: req.params.contactId,
                name: req.body?.name,
                relation: req.body?.relation,
                phone: req.body?.phone,
            });
            return res.status(200).json(result);
        } catch (error) {
            return res.status(400).json({
                success: false,
                message: error.message || "Gagal memperbarui kontak.",
            });
        }
    }
);

app.patch(
    "/api/emergency-contacts/:contactId/status",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const result = await setContactActive({
                patientUid: req.user.uid,
                contactId: req.params.contactId,
                isActive: req.body?.isActive,
            });
            return res.status(200).json(result);
        } catch (error) {
            return res.status(400).json({
                success: false,
                message: error.message || "Gagal memperbarui status kontak.",
            });
        }
    }
);

app.patch(
    "/api/emergency-contacts/:contactId/priority",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const result = await setContactPriority({
                patientUid: req.user.uid,
                contactId: req.params.contactId,
                priority: req.body?.priority,
            });
            return res.status(200).json(result);
        } catch (error) {
            return res.status(400).json({
                success: false,
                message: error.message || "Gagal memperbarui prioritas kontak.",
            });
        }
    }
);

app.post(
    "/api/emergency-contacts/:contactId/resend",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const result = await resendInvitation({
                patientUid: req.user.uid,
                contactId: req.params.contactId,
            });
            return res.status(200).json(result);
        } catch (error) {
            return res.status(400).json({
                success: false,
                message: error.message || "Gagal mengirim ulang undangan.",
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
            const { score, location } = req.body ?? {};

            const result = await sendEmergencyAlertToActiveContacts({
                patientUid: req.user.uid,
                score,
                location,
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


// ======================================
// PAYMENT GATEWAY SANDBOX (MIDTRANS / DEMO)
// ======================================
app.post(
    "/api/payments/create-transaction",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { plan = "monthly" } = req.body ?? {};
            const isYearly = plan === "yearly";
            const amount = isYearly ? 249000 : 29000;
            const planLabel = isYearly
                ? "NaDy Pro Tahunan (24/7)"
                : "NaDy Pro Bulanan (24/7)";
            const orderId = `NADY-${req.user.uid.slice(0, 6).toUpperCase()}-${Date.now()}`;
            const serverKey = (process.env.MIDTRANS_SERVER_KEY || "").trim();

            if (serverKey) {
                const authHeader = Buffer.from(`${serverKey}:`).toString(
                    "base64"
                );
                const snapRes = await fetch(
                    "https://app.sandbox.midtrans.com/snap/v1/transactions",
                    {
                        method: "POST",
                        headers: {
                            Accept: "application/json",
                            "Content-Type": "application/json",
                            Authorization: `Basic ${authHeader}`,
                        },
                        body: JSON.stringify({
                            transaction_details: {
                                order_id: orderId,
                                gross_amount: amount,
                            },
                            item_details: [
                                {
                                    id: `nady-pro-${plan}`,
                                    price: amount,
                                    quantity: 1,
                                    name: planLabel,
                                },
                            ],
                            customer_details: {
                                email: req.user.email || undefined,
                            },
                        }),
                    }
                );

                const snapData = await snapRes.json();
                if (!snapRes.ok) {
                    return res.status(400).json({
                        success: false,
                        message:
                            snapData.error_messages?.join(", ") ||
                            "Gagal membuat transaksi Midtrans Sandbox.",
                    });
                }

                return res.status(200).json({
                    success: true,
                    mode: "midtrans_sandbox",
                    orderId,
                    amount,
                    plan,
                    snapToken: snapData.token,
                    redirectUrl: snapData.redirect_url,
                });
            }

            // Mode Sandbox Demo (jika MIDTRANS_SERVER_KEY belum diset di .env)
            return res.status(200).json({
                success: true,
                mode: "sandbox_demo",
                orderId,
                amount,
                plan,
                redirectUrl: null,
            });
        } catch (error) {
            console.error("Create Payment Error:", error.message);
            return res.status(500).json({
                success: false,
                message: "Gagal memproses pembuatan transaksi.",
            });
        }
    }
);

app.post(
    "/api/payments/verify-sandbox",
    verifyFirebaseToken,
    async (req, res) => {
        try {
            const { orderId, plan = "monthly", amount = 29000 } = req.body ?? {};
            if (!orderId || typeof orderId !== "string") {
                return res.status(400).json({
                    success: false,
                    message: "Order ID tidak valid.",
                });
            }

            const { db } = require("./firebase_admin");
            const nowIso = new Date().toISOString();

            const userRef = db.collection("users").doc(req.user.uid);
            await Promise.all([
                userRef.set(
                    {
                        subscriptionStatus: "pro",
                        subscriptionPlan: plan,
                        subscriptionUpdatedAt: nowIso,
                    },
                    { merge: true }
                ),
                userRef.collection("payment_receipts").doc(orderId).set({
                    orderId,
                    plan,
                    amount,
                    status: "paid_sandbox",
                    paidAtIso: nowIso,
                }),
            ]);

            return res.status(200).json({
                success: true,
                subscriptionStatus: "pro",
                orderId,
                message: "Paket Pro 24/7 berhasil diaktifkan (Sandbox)!",
            });
        } catch (error) {
            console.error("Verify Payment Error:", error);
            return res.status(500).json({
                success: false,
                message: `Gagal memverifikasi pembayaran sandbox: ${error.message}`,
            });
        }
    }
);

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

