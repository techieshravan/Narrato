import type { Config } from "tailwindcss";

export default {
  darkMode: "class",
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        ink: "#0b0f0d",
        moss: "#121817",
        fern: "#1ed760",
        mint: "#70e4d7",
        rose: "#ff6b8a",
        paper: "#f7faf8"
      },
      boxShadow: {
        soft: "0 18px 60px rgba(0, 0, 0, 0.18)"
      }
    }
  },
  plugins: []
} satisfies Config;
