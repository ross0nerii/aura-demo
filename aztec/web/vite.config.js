import { defineConfig } from 'vite';
import { nodePolyfills } from 'vite-plugin-node-polyfills';
export default defineConfig({base:'./',plugins:[nodePolyfills({globals:{Buffer:true,process:true,global:true}})],build:{target:'esnext'},server:{strictPort:true}});
