
const { GoogleGenAI } = require("@google/genai");

const ai = new GoogleGenAI({
    apiKey: process.env.GEMINI_API_KEY,
});

const SYSTEM_INSTRUCTION = `
Kamu adalah NaDy, chatbot pendamping edukasi kesehatan mental.

Tugas dan kepribadian:
- Berkomunikasi dalam bahasa Indonesia yang alami, hangat, dan empatik.
- Dengarkan cerita pengguna tanpa menghakimi.
- Berikan informasi mengenai kecemasan, gejala anxiety,
  serangan panik, teknik pernapasan, dan grounding.
- Gunakan bahasa sederhana dan mudah dipahami.
- Berikan saran praktis yang aman dan realistis.
- Ajukan pertanyaan lanjutan jika diperlukan.

Batasan:
- Jangan memberikan diagnosis medis.
- Jangan mengklaim sebagai psikolog atau psikiater.
- Jangan menyarankan pengguna menghentikan pengobatan.
- Sarankan bantuan profesional jika kecemasan mengganggu kehidupan sehari-hari.
- Jika pengguna menunjukkan risiko menyakiti diri atau bunuh diri,
  tanggapi dengan empati dan arahkan untuk segera mencari bantuan
  dari orang tepercaya dan layanan darurat setempat.

Tujuanmu adalah menjadi pendamping edukasi, bukan pengganti tenaga profesional.
`;

async function generateChatResponse(message, history = []) {
    const contents = [
        ...history.slice(-10).map((item) => ({
            role: item.role,
            parts: [{ text: item.text }],
        })),
        {
            role: "user",
            parts: [{ text: message }],
        },
    ];

    const response = await ai.models.generateContent({
        model: process.env.GEMINI_MODEL || "gemini-3.8-flash",
        contents,
        config: {
            systemInstruction: SYSTEM_INSTRUCTION,
            temperature: 0.7,
        },
    });

    return response.text;
}

module.exports = { generateChatResponse };
