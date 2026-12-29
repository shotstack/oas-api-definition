// Node SDK generation. generate-node.sh sets SDK_SPEC and SDK_OUTPUT.
// Relative imports carry `.js` so the compiled output runs as Node ESM.
export default {
  input: process.env.SDK_SPEC,
  output: {
    path: process.env.SDK_OUTPUT,
    importFileExtension: '.js',
  },
  plugins: ['@hey-api/typescript', '@hey-api/sdk'],
};
