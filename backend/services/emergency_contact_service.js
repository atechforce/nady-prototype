
const { db } = require("../firebase_admin");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");

// ======================================================
// 1. MEMBUAT DAN MENGIRIM UNDANGAN PARTNER
// ======================================================

async function createInvitation({
    patientUid,
    partnerEmail,
    name,
    relation,
    phone,
}) {
    const normalizedEmail = partnerEmail.trim().toLowerCase();

    if (
        !normalizedEmail ||
        !name.trim() ||
        !relation.trim() ||
        !phone.trim()
    ) {
        throw new Error("Semua data kontak wajib diisi.");
    }

    // Mencari akun Partner berdasarkan email.
    const partnerSnapshot = await db
        .collection("users")
        .where("email", "==", normalizedEmail)
        .limit(2)
        .get();

    if (partnerSnapshot.empty) {
        throw new Error(
            "Akun Partner dengan email tersebut tidak ditemukan."
        );
    }

    if (partnerSnapshot.size > 1) {
        throw new Error(
            "Email Partner tidak terdaftar secara unik."
        );
    }

    const partnerDoc = partnerSnapshot.docs[0];
    const partnerUid = partnerDoc.id;
    const partnerData = partnerDoc.data();

    if (partnerData.role !== "partner") {
        throw new Error("Email tersebut bukan akun Partner.");
    }

    if (partnerUid === patientUid) {
        throw new Error("Kamu tidak dapat mengundang akun sendiri.");
    }

    // Referensi dokumen Patient.
    const patientRef = db.collection("users").doc(patientUid);

    const contactCollection = patientRef.collection(
        "emergency_contacts"
    );

    // Membuat ID undangan.
    const invitationRef = db
        .collection("emergency_invitations")
        .doc();

    const contactRef = contactCollection.doc(invitationRef.id);

    // Masa berlaku undangan 24 jam.
    const expiresAt = Timestamp.fromDate(
        new Date(Date.now() + 24 * 60 * 60 * 1000)
    );

    // Menggunakan transaksi untuk memeriksa batas kontak.
    return db.runTransaction(async (transaction) => {

        // Membaca data Patient.
        const patientSnapshot = await transaction.get(patientRef);

        if (
            !patientSnapshot.exists ||
            patientSnapshot.data().role !== "patient"
        ) {
            throw new Error(
                "Hanya akun Patient yang dapat mengirim undangan."
            );
        }

        const patientData = patientSnapshot.data();

        // Menentukan batas berdasarkan paket.
        const subscriptionStatus = (
            patientData.subscriptionStatus || "free"
        ).toLowerCase();

        const maxContacts =
            subscriptionStatus === "pro" ? 10 : 1;

        // Mengambil seluruh kontak Patient.
        const contactsSnapshot = await transaction.get(
            contactCollection
        );

        const now = Timestamp.now();

        let totalContacts = 0;
        let existingPendingInvitation = false;

        contactsSnapshot.forEach((doc) => {
            const contact = doc.data();

            const isPending = contact.status === "pending";
            const isAccepted = contact.status === "accepted";

            // Hanya pending dan accepted yang dihitung.
            if (!isPending && !isAccepted) {
                return;
            }

            // Pending yang sudah kedaluwarsa tidak dihitung.
            if (
                isPending &&
                contact.expiresAt &&
                contact.expiresAt.toMillis() <= now.toMillis()
            ) {
                return;
            }

            totalContacts++;

            // Mencegah undangan pending ganda ke Partner yang sama.
            if (
                isPending &&
                contact.partnerUid === partnerUid
            ) {
                existingPendingInvitation = true;
            }
        });

        if (existingPendingInvitation) {
            throw new Error(
                "Undangan untuk Partner ini masih menunggu respons."
            );
        }

        // Memeriksa batas jumlah kontak.
        if (totalContacts >= maxContacts) {
            if (subscriptionStatus === "pro") {
                throw new Error(
                    "Batas maksimal 10 emergency contact untuk paket Pro sudah tercapai."
                );
            }

            throw new Error(
                "Paket Free hanya dapat memiliki 1 emergency contact. Silakan upgrade ke Pro untuk menambahkan lebih banyak kontak."
            );
        }

        // Data undangan.
        const invitationData = {
            invitationId: invitationRef.id,

            patientUid,
            patientName: patientData.name || "Patient",

            partnerUid,
            partnerEmail: normalizedEmail,
            email: normalizedEmail,

            name: name.trim(),
            relation: relation.trim(),
            phone: phone.trim(),

            status: "pending",
            isActive: false,
            priority: 1,

            createdAt: FieldValue.serverTimestamp(),
            invitedAt: FieldValue.serverTimestamp(),
            respondedAt: null,

            expiresAt,
        };

        // Menyimpan undangan dan kontak secara bersamaan.
        transaction.set(invitationRef, invitationData);
        transaction.set(contactRef, invitationData);

        return {
            success: true,
            invitationId: invitationRef.id,
            status: "pending",
            subscriptionStatus,
            totalContacts: totalContacts + 1,
            maxContacts,
            message: "Undangan berhasil dikirim.",
        };
    });
}


// ======================================================
// 2. MENGAMBIL DAFTAR UNDANGAN UNTUK PARTNER
// ======================================================

async function getPartnerInvitations(partnerUid) {
    const snapshot = await db
        .collection("emergency_invitations")
        .where("partnerUid", "==", partnerUid)
        .where("status", "==", "pending")
        .get();

    const now = Timestamp.now();
    const invitations = [];

    for (const doc of snapshot.docs) {
        const data = doc.data();

        // Memeriksa apakah undangan sudah kedaluwarsa.
        if (
            data.expiresAt &&
            data.expiresAt.toMillis() <= now.toMillis()
        ) {
            const patientContactRef = db
                .collection("users")
                .doc(data.patientUid)
                .collection("emergency_contacts")
                .doc(doc.id);

            const batch = db.batch();

            batch.update(doc.ref, {
                status: "expired",
                isActive: false,
            });

            batch.update(patientContactRef, {
                status: "expired",
                isActive: false,
            });

            await batch.commit();

            continue;
        }

        invitations.push({
            id: doc.id,
            patientName: data.patientName || "Patient",
            name: data.name,
            relation: data.relation,
            phone: data.phone,
            status: data.status,
            createdAt: data.createdAt,
            expiresAt: data.expiresAt,
        });
    }

    return invitations;
}


// ======================================================
// 3. PARTNER MENERIMA ATAU MENOLAK UNDANGAN
// ======================================================

async function respondToInvitation({
    invitationId,
    partnerUid,
    response,
}) {
    if (!["accepted", "rejected"].includes(response)) {
        throw new Error("Respons undangan tidak valid.");
    }

    const invitationRef = db
        .collection("emergency_invitations")
        .doc(invitationId);

    return db.runTransaction(async (transaction) => {

        const invitationSnapshot = await transaction.get(
            invitationRef
        );

        if (!invitationSnapshot.exists) {
            throw new Error("Undangan tidak ditemukan.");
        }

        const data = invitationSnapshot.data();

        // Memastikan undangan milik Partner yang login.
        if (data.partnerUid !== partnerUid) {
            throw new Error(
                "Kamu tidak memiliki akses ke undangan ini."
            );
        }

        if (data.status !== "pending") {
            throw new Error("Undangan ini sudah diproses.");
        }

        // Memeriksa masa berlaku undangan.
        const expired =
            data.expiresAt &&
            data.expiresAt.toMillis() <= Timestamp.now().toMillis();

        const patientContactRef = db
            .collection("users")
            .doc(data.patientUid)
            .collection("emergency_contacts")
            .doc(invitationId);

        if (expired) {
            transaction.update(invitationRef, {
                status: "expired",
                isActive: false,
            });

            transaction.update(patientContactRef, {
                status: "expired",
                isActive: false,
            });

            return {
                success: false,
                status: "expired",
                message: "Masa berlaku undangan sudah habis.",
            };
        }

        const isAccepted = response === "accepted";

        const updateData = {
            status: response,
            isActive: isAccepted,
            respondedAt: FieldValue.serverTimestamp(),
        };

        // Memperbarui dokumen undangan.
        transaction.update(invitationRef, updateData);

        // Memperbarui kontak milik Patient.
        transaction.update(patientContactRef, updateData);

        return {
            success: true,
            status: response,
            message: isAccepted
                ? "Undangan berhasil diterima."
                : "Undangan ditolak.",
        };
    });
}

// ======================================================
// 4. MENGELOLA KONTAK PATIENT
// ======================================================

function validateContactFields({ name, relation, phone }) {
    if (
        typeof name !== "string" || !name.trim() ||
        typeof relation !== "string" || !relation.trim() ||
        typeof phone !== "string" || !phone.trim()
    ) {
        throw new Error("Nama, hubungan, dan nomor HP wajib diisi.");
    }
    if (phone.trim().length < 8) {
        throw new Error("Nomor HP terlalu pendek.");
    }
}

async function updateContact({
    patientUid,
    contactId,
    name,
    relation,
    phone,
}) {
    if (!patientUid || typeof patientUid !== "string") {
        throw new Error("UID Patient tidak valid.");
    }
    if (!contactId || typeof contactId !== "string" || !contactId.trim()) {
        throw new Error("ID kontak tidak valid.");
    }
    validateContactFields({ name, relation, phone });

    const contactRef = db.collection("users").doc(patientUid)
        .collection("emergency_contacts").doc(contactId.trim());
    const invitationRef = db.collection("emergency_invitations")
        .doc(contactId.trim());

    return db.runTransaction(async (transaction) => {
        const contactSnap = await transaction.get(contactRef);
        if (!contactSnap.exists) throw new Error("Kontak tidak ditemukan.");

        const data = contactSnap.data();
        const updateData = {
            name: name.trim(),
            relation: relation.trim(),
            phone: phone.trim(),
            updatedAt: FieldValue.serverTimestamp(),
        };

        transaction.update(contactRef, updateData);
        transaction.update(invitationRef, updateData);

        return { success: true, message: "Kontak berhasil diperbarui." };
    });
}

async function setContactActive({ patientUid, contactId, isActive }) {
    if (!patientUid || typeof patientUid !== "string") {
        throw new Error("UID Patient tidak valid.");
    }
    if (!contactId || typeof contactId !== "string") {
        throw new Error("ID kontak tidak valid.");
    }
    if (typeof isActive !== "boolean") {
        throw new Error("Status aktif tidak valid.");
    }

    const contactRef = db.collection("users").doc(patientUid)
        .collection("emergency_contacts").doc(contactId.trim());

    return db.runTransaction(async (transaction) => {
        const snap = await transaction.get(contactRef);
        if (!snap.exists) throw new Error("Kontak tidak ditemukan.");
        const data = snap.data();
        if (data.status !== "accepted" && isActive) {
            throw new Error("Kontak harus menerima undangan terlebih dahulu.");
        }
        transaction.update(contactRef, {
            isActive: isActive && data.status === "accepted",
            updatedAt: FieldValue.serverTimestamp(),
        });
        return { success: true, message: "Status kontak berhasil diperbarui." };
    });
}

async function setContactPriority({ patientUid, contactId, priority }) {
    if (!patientUid || typeof patientUid !== "string") {
        throw new Error("UID Patient tidak valid.");
    }
    const numericPriority = Number(priority);
    if (!Number.isInteger(numericPriority) || numericPriority < 1 || numericPriority > 10) {
        throw new Error("Prioritas harus berupa angka 1 sampai 10.");
    }

    const contactRef = db.collection("users").doc(patientUid)
        .collection("emergency_contacts").doc(contactId.trim());
    const invitationRef = db.collection("emergency_invitations")
        .doc(contactId.trim());

    return db.runTransaction(async (transaction) => {
        const snap = await transaction.get(contactRef);
        if (!snap.exists) throw new Error("Kontak tidak ditemukan.");
        transaction.update(contactRef, {
            priority: numericPriority,
            updatedAt: FieldValue.serverTimestamp(),
        });
        transaction.update(invitationRef, {
            priority: numericPriority,
            updatedAt: FieldValue.serverTimestamp(),
        });
        return { success: true, message: "Prioritas kontak berhasil diperbarui." };
    });
}

async function resendInvitation({ patientUid, contactId }) {
    if (!patientUid || typeof patientUid !== "string") {
        throw new Error("UID Patient tidak valid.");
    }
    if (!contactId || typeof contactId !== "string") {
        throw new Error("ID kontak tidak valid.");
    }

    const contactRef = db.collection("users").doc(patientUid)
        .collection("emergency_contacts").doc(contactId.trim());
    const invitationRef = db.collection("emergency_invitations")
        .doc(contactId.trim());
    const expiresAt = Timestamp.fromDate(
        new Date(Date.now() + 24 * 60 * 60 * 1000)
    );

    return db.runTransaction(async (transaction) => {
        const contactSnap = await transaction.get(contactRef);
        const invitationSnap = await transaction.get(invitationRef);
        if (!contactSnap.exists || !invitationSnap.exists) {
            throw new Error("Undangan atau kontak tidak ditemukan.");
        }
        const data = contactSnap.data();
        if (data.status === "accepted") {
            throw new Error("Kontak yang sudah aktif tidak perlu diundang ulang.");
        }

        const updateData = {
            status: "pending",
            isActive: false,
            respondedAt: null,
            invitedAt: FieldValue.serverTimestamp(),
            expiresAt,
            updatedAt: FieldValue.serverTimestamp(),
        };
        transaction.update(contactRef, updateData);
        transaction.update(invitationRef, updateData);
        return { success: true, message: "Undangan berhasil dikirim ulang." };
    });
}


// ======================================================
// 4. EXPORT FUNGSI
// ======================================================

module.exports = {
    createInvitation,
    getPartnerInvitations,
    respondToInvitation,
    updateContact,
    setContactActive,
    setContactPriority,
    resendInvitation,
};
