
const { messaging, db } = require("../firebase_admin");
const { FieldValue } = require("firebase-admin/firestore");

async function registerPartnerFcmToken({ uid, token }) {
    if (!uid || typeof uid !== "string") {
        const err = new Error("UID pengguna tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    if (!token || typeof token !== "string" || !token.trim()) {
        const err = new Error("FCM token tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const cleanToken = token.trim();
    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();

    if (!userSnap.exists) {
        const err = new Error("Profil pengguna tidak ditemukan.");
        err.statusCode = 404;
        throw err;
    }

    if (userSnap.data().role !== "partner") {
        const err = new Error(
            "Hanya akun Partner yang dapat mendaftarkan token notifikasi."
        );
        err.statusCode = 403;
        throw err;
    }

    // Lepaskan token yang sama dari akun lain jika perangkat berganti akun.
    const existingOwners = await db
        .collection("users")
        .where("fcmTokens", "array-contains", cleanToken)
        .get();

    const batch = db.batch();
    for (const doc of existingOwners.docs) {
        if (doc.id !== uid) {
            batch.update(doc.ref, {
                fcmTokens: FieldValue.arrayRemove(cleanToken),
                fcmTokenUpdatedAt: FieldValue.serverTimestamp(),
            });
        }
    }

    batch.set(
        userRef,
        {
            fcmTokens: FieldValue.arrayUnion(cleanToken),
            fcmTokenUpdatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
    );

    await batch.commit();

    return {
        success: true,
        message: "FCM token Partner berhasil disimpan.",
    };
}

async function unregisterPartnerFcmToken({ uid, token }) {
    if (!uid || typeof uid !== "string") {
        const err = new Error("UID pengguna tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    if (!token || typeof token !== "string" || !token.trim()) {
        const err = new Error("FCM token tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const cleanToken = token.trim();
    const userRef = db.collection("users").doc(uid);

    await userRef.set(
        {
            fcmTokens: FieldValue.arrayRemove(cleanToken),
            fcmTokenUpdatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
    );

    return {
        success: true,
        message: "FCM token berhasil dihapus.",
    };
}

async function sendPushNotification({
    token,
    title,
    body,
    data = {},
}) {
    if (!token || typeof token !== "string") {
        throw new Error("FCM token tidak valid.");
    }

    const message = {
        token,
        notification: {
            title,
            body,
        },
        data: Object.fromEntries(
            Object.entries(data).map(([key, value]) => [
                key,
                String(value),
            ])
        ),
        android: {
            priority: "high",
        },
    };

    const response = await messaging.send(message);

    return {
        success: true,
        messageId: response,
    };
}

const INVALID_TOKEN_CODES = new Set([
    "messaging/registration-token-not-registered",
    "messaging/invalid-registration-token",
]);

async function sendEmergencyAlertToActiveContacts({
    patientUid,
    score = 0,
    location = null,
}) {
    if (!patientUid || typeof patientUid !== "string") {
        const err = new Error("UID Patient tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const patientRef = db.collection("users").doc(patientUid);
    const patientSnap = await patientRef.get();

    if (!patientSnap.exists) {
        const err = new Error("Profil Patient tidak ditemukan.");
        err.statusCode = 404;
        throw err;
    }

    const patientData = patientSnap.data();

    if (patientData.role !== "patient") {
        const err = new Error(
            "Hanya akun Patient yang dapat mengirim peringatan darurat."
        );
        err.statusCode = 403;
        throw err;
    }

    const patientName =
        (typeof patientData.name === "string" && patientData.name.trim()) ||
        "Pengguna NaDy";

    const numericScore = Number.isFinite(Number(score)) ? Number(score) : 0;
    const roundedScore = Math.round(numericScore);

    // Ambil hanya kontak darurat yang sudah accepted dan aktif.
    const contactsSnap = await patientRef
        .collection("emergency_contacts")
        .where("status", "==", "accepted")
        .where("isActive", "==", true)
        .get();

    if (contactsSnap.empty) {
        return {
            success: false,
            message: "Tidak ada kontak darurat aktif yang dapat dihubungi.",
            sentContacts: 0,
            totalSent: 0,
            totalFailed: 0,
            results: [],
        };
    }

    // Firestore tidak menjamin urutan hasil query tanpa orderBy. Prioritas
    // kontak harus diterapkan sebelum pengiriman dan eskalasi.
    const orderedContactDocs = [...contactsSnap.docs].sort((a, b) => {
        const priorityA = Number(a.data().priority || 1);
        const priorityB = Number(b.data().priority || 1);
        return priorityA - priorityB;
    });

    const nowIso = new Date().toISOString();
    const alertRef = db.collection("emergency_alerts").doc();
    const alertId = alertRef.id;
    const results = [];
    const partnerUids = [];
    let totalSent = 0;
    let totalFailed = 0;
    let sentContacts = 0;

    for (const contactDoc of orderedContactDocs) {
        const contact = contactDoc.data();
        const partnerUid = contact.partnerUid;
        const contactName = contact.name || "Partner";

        if (!partnerUid || typeof partnerUid !== "string") {
            results.push({
                contactId: contactDoc.id,
                contactName,
                partnerUid: null,
                status: "skipped_no_partner_uid",
                sentTokens: 0,
                failedTokens: 0,
            });
            continue;
        }

        if (!partnerUids.includes(partnerUid)) {
            partnerUids.push(partnerUid);
        }

        const partnerSnap = await db.collection("users").doc(partnerUid).get();
        const partnerData = partnerSnap.exists ? partnerSnap.data() : null;
        const tokens = Array.isArray(partnerData?.fcmTokens)
            ? partnerData.fcmTokens.filter(
                (t) => typeof t === "string" && t.trim().length > 0
            )
            : [];

        if (tokens.length === 0) {
            results.push({
                contactId: contactDoc.id,
                contactName,
                partnerUid,
                status: "no_fcm_token",
                sentTokens: 0,
                failedTokens: 0,
            });
            continue;
        }

        let contactSent = 0;
        let contactFailed = 0;
        const invalidTokens = [];

        for (const token of tokens) {
            const locationUrl =
                location && typeof location.mapsUrl === "string"
                    ? location.mapsUrl
                    : "";
            const bodyText = locationUrl
                ? `${patientName} menunjukkan tanda kecemasan (skor ${roundedScore}). Lokasi: ${locationUrl}`
                : `${patientName} menunjukkan tanda kecemasan (skor ${roundedScore}). Mohon segera hubungi.`;

            try {
                await sendPushNotification({
                    token,
                    title: "Peringatan Darurat NaDy",
                    body: bodyText,
                    data: {
                        type: "emergency_alert",
                        alertId,
                        patientUid,
                        patientName,
                        score: String(roundedScore),
                        time: nowIso,
                        contactNames: contactName,
                        locationUrl,
                        latitude:
                            location?.latitude != null
                                ? String(location.latitude)
                                : "",
                        longitude:
                            location?.longitude != null
                                ? String(location.longitude)
                                : "",
                    },
                });
                contactSent++;
                totalSent++;
            } catch (err) {
                contactFailed++;
                totalFailed++;
                const code = err?.code || err?.errorInfo?.code || "";
                if (INVALID_TOKEN_CODES.has(code)) {
                    invalidTokens.push(token);
                }
                console.error(
                    `Gagal kirim FCM ke Partner ${partnerUid}:`,
                    err.message
                );
            }
        }

        // Bersihkan token yang sudah tidak valid dari dokumen Partner.
        if (invalidTokens.length > 0) {
            await db.collection("users").doc(partnerUid).set(
                {
                    fcmTokens: FieldValue.arrayRemove(...invalidTokens),
                    fcmTokenUpdatedAt: FieldValue.serverTimestamp(),
                },
                { merge: true }
            );
        }

        if (contactSent > 0) {
            sentContacts++;
        }

        results.push({
            contactId: contactDoc.id,
            contactName,
            partnerUid,
            status: contactSent > 0 ? "sent" : "failed",
            sentTokens: contactSent,
            failedTokens: contactFailed,
        });
    }

    const alertPayload = {
        alertId,
        patientUid,
        patientName,
        score: roundedScore,
        location: location || null,
        partnerUids,
        responses: {},
        sentContacts,
        totalSent,
        totalFailed,
        results,
        createdAt: FieldValue.serverTimestamp(),
        createdAtIso: nowIso,
    };

    // Simpan ke emergency_alerts (untuk riwayat & respons persisten) dan alert_logs Patient.
    await Promise.all([
        alertRef.set(alertPayload),
        patientRef.collection("alert_logs").doc(alertId).set(alertPayload),
    ]);

    // Timer eskalasi otomatis (UC-013 alt 3a): jika dalam 2 menit belum ada respons,
    // kirim pengingat eskalasi ke seluruh kontak aktif.
    setTimeout(async () => {
        try {
            const latestSnap = await alertRef.get();
            if (!latestSnap.exists) return;
            const latestData = latestSnap.data();
            if (latestData.lastResponseStatus) return;

            for (const pUid of partnerUids) {
                const uSnap = await db.collection("users").doc(pUid).get();
                const tokens =
                    uSnap.exists && Array.isArray(uSnap.data().fcmTokens)
                        ? uSnap.data().fcmTokens
                        : [];
                for (const token of tokens) {
                    try {
                        await sendPushNotification({
                            token,
                            title: "Pengingat Eskalasi Darurat NaDy",
                            body: `Belum ada respons untuk ${patientName} (skor ${roundedScore}). Mohon segera periksa.`,
                            data: {
                                type: "emergency_alert",
                                alertId,
                                patientUid,
                                patientName,
                                score: String(roundedScore),
                                escalationTimeout: "true",
                            },
                        });
                    } catch (_) {}
                }
            }
        } catch (err) {
            console.error("Escalation Timeout Error:", err.message);
        }
    }, 120000);

    return {
        success: totalSent > 0,
        alertId,
        message:
            totalSent > 0
                ? `Notifikasi darurat terkirim ke ${sentContacts} kontak aktif.`
                : "Kontak aktif ditemukan, tetapi belum ada perangkat Partner yang siap menerima notifikasi.",
        sentContacts,
        totalSent,
        totalFailed,
        results,
    };
}

const PARTNER_RESPONSE_LABELS = {
    calling: "Kontak sedang menghubungi",
    onTheWay: "Kontak menuju lokasi",
    unavailable: "Kontak tidak bisa sekarang",
};

async function getPartnerAlerts(partnerUid) {
    if (!partnerUid || typeof partnerUid !== "string") {
        const err = new Error("UID Partner tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const snapshot = await db
        .collection("emergency_alerts")
        .where("partnerUids", "array-contains", partnerUid)
        .get();

    const alerts = snapshot.docs.map((doc) => {
        const data = doc.data();
        const myResponse =
            data.responses && data.responses[partnerUid]
                ? data.responses[partnerUid]
                : null;

        return {
            alertId: doc.id,
            patientUid: data.patientUid || "",
            patientName: data.patientName || "Pengguna NaDy",
            score: Number(data.score || 0),
            createdAtIso:
                data.createdAtIso ||
                data.createdAt?.toDate?.()?.toISOString?.() ||
                new Date().toISOString(),
            responseStatus: myResponse?.status || "none",
            responseLabel: myResponse?.label || "Belum direspons",
        };
    });

    alerts.sort((a, b) =>
        b.createdAtIso.localeCompare(a.createdAtIso)
    );

    return alerts.slice(0, 20);
}

async function respondToEmergencyAlert({
    alertId,
    partnerUid,
    responseType,
}) {
    if (!alertId || typeof alertId !== "string" || !alertId.trim()) {
        const err = new Error("ID peringatan tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const label = PARTNER_RESPONSE_LABELS[responseType];
    if (!label) {
        const err = new Error("Jenis respons Partner tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    const alertRef = db.collection("emergency_alerts").doc(alertId.trim());
    const alertSnap = await alertRef.get();

    if (!alertSnap.exists) {
        const err = new Error("Data peringatan tidak ditemukan.");
        err.statusCode = 404;
        throw err;
    }

    const alertData = alertSnap.data();
    const partnerUids = Array.isArray(alertData.partnerUids)
        ? alertData.partnerUids
        : [];

    if (!partnerUids.includes(partnerUid)) {
        const err = new Error(
            "Anda tidak memiliki akses untuk merespons peringatan ini."
        );
        err.statusCode = 403;
        throw err;
    }

    const partnerSnap = await db.collection("users").doc(partnerUid).get();
    const partnerName =
        (partnerSnap.exists &&
            typeof partnerSnap.data().name === "string" &&
            partnerSnap.data().name.trim()) ||
        "Partner";

    const updatedAtIso = new Date().toISOString();
    const responseRecord = {
        status: responseType,
        label,
        partnerUid,
        partnerName,
        updatedAtIso,
    };

    const patientLogRef = db
        .collection("users")
        .doc(alertData.patientUid)
        .collection("alert_logs")
        .doc(alertId.trim());

    await Promise.all([
        alertRef.update({
            [`responses.${partnerUid}`]: responseRecord,
            lastResponderUid: partnerUid,
            lastResponderName: partnerName,
            lastResponseStatus: responseType,
            lastResponseLabel: label,
            lastResponseAtIso: updatedAtIso,
        }),
        patientLogRef.set(
            {
                [`responses.${partnerUid}`]: responseRecord,
                lastResponderUid: partnerUid,
                lastResponderName: partnerName,
                lastResponseStatus: responseType,
                lastResponseLabel: label,
                lastResponseAtIso: updatedAtIso,
            },
            { merge: true }
        ),
    ]);

    // Eskalasi otomatis jika Partner memilih "Tidak bisa sekarang" (unavailable).
    const escalatedTo = [];
    if (responseType === "unavailable" && alertData.patientUid) {
        const existingResponses = alertData.responses || {};
        const contactsSnap = await db
            .collection("users")
            .doc(alertData.patientUid)
            .collection("emergency_contacts")
            .where("status", "==", "accepted")
            .where("isActive", "==", true)
            .get();

        for (const doc of contactsSnap.docs) {
            const c = doc.data();
            const nextUid = c.partnerUid;
            if (
                !nextUid ||
                nextUid === partnerUid ||
                existingResponses[nextUid]
            ) {
                continue;
            }
            const nextUserSnap = await db.collection("users").doc(nextUid).get();
            const tokens =
                nextUserSnap.exists &&
                Array.isArray(nextUserSnap.data().fcmTokens)
                    ? nextUserSnap.data().fcmTokens
                    : [];
            for (const token of tokens) {
                try {
                    await sendPushNotification({
                        token,
                        title: "Eskalasi Darurat NaDy",
                        body: `${partnerName} sedang tidak bisa merespons. ${alertData.patientName || "Patient"} membutuhkan bantuan segera.`,
                        data: {
                            type: "emergency_alert",
                            alertId: alertId.trim(),
                            patientUid: alertData.patientUid,
                            patientName: alertData.patientName || "Pengguna NaDy",
                            score: String(alertData.score || 0),
                            escalatedFrom: partnerName,
                        },
                    });
                } catch (err) {
                    console.error(
                        `Gagal eskalasi FCM ke ${nextUid}:`,
                        err.message
                    );
                }
            }
            escalatedTo.push(c.name || nextUid);
        }
    }

    return {
        success: true,
        alertId: alertId.trim(),
        responseStatus: responseType,
        responseLabel: label,
        partnerName,
        updatedAtIso,
        escalatedTo,
        message:
            escalatedTo.length > 0
                ? `Respons "${label}" berhasil disimpan dan dieskalasikan ke ${escalatedTo.join(", ")}.`
                : `Respons "${label}" berhasil disimpan.`,
    };
}

async function getPatientLatestAlertStatus(patientUid, alertId) {
    if (!patientUid || typeof patientUid !== "string") {
        const err = new Error("UID Patient tidak valid.");
        err.statusCode = 400;
        throw err;
    }

    if (alertId && typeof alertId === "string" && alertId.trim()) {
        const doc = await db
            .collection("emergency_alerts")
            .doc(alertId.trim())
            .get();

        if (!doc.exists || doc.data().patientUid !== patientUid) {
            return null;
        }

        const data = doc.data();
        return {
            alertId: doc.id,
            lastResponderName: data.lastResponderName || null,
            lastResponseStatus: data.lastResponseStatus || null,
            lastResponseLabel: data.lastResponseLabel || null,
            lastResponseAtIso: data.lastResponseAtIso || null,
        };
    }

    return null;
}

module.exports = {
    sendPushNotification,
    registerPartnerFcmToken,
    unregisterPartnerFcmToken,
    sendEmergencyAlertToActiveContacts,
    getPartnerAlerts,
    respondToEmergencyAlert,
    getPatientLatestAlertStatus,
};
