import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // Capacitor 需要相对路径的 base，或者用 './'
  base: './',
  build: {
    outDir: 'dist',
    assetsDir: 'assets',
  },
  server: {
    host: '0.0.0.0', // 手机可以通过局域网 IP 访问
    port: 5173,
    strictPort: false,
  },
})
