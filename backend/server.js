
require("dotenv").config();

const express = require("express");
const cors = require("cors");
const { generateChatResponse } = require("./services/gemini_service");

const app = express();
const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json({ limit: "20kb" }));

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

        res.json({
            success: true,
            reply,
        });
    } catch (error) {
        console.error("Gemini Error:", error.message);

        res.status(500).json({
            success: false,
            message: "NaDy sedang mengalami gangguan. Coba lagi nanti.",
        });
    }
});

app.listen(PORT, "0.0.0.0", () => {
    console.log(`NaDy Backend berjalan di port ${PORT}`);
});
