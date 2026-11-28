# TypeScript 5.9.3

`typescript.min.js` is the TypeScript 5.9.3 compiler published by Microsoft. OrionekoX minifies the upstream `lib/typescript.js` for distribution. The license and third-party notices retain their upstream wording with LF line endings.

- [TypeScript 5.9.3 release](https://github.com/microsoft/TypeScript/releases/tag/v5.9.3)
- [npm archive](https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz) with SHA-256 `10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3`
- Minified compiler with SHA-256 `849175bc46d4abfa4b4a671303e54bf3916aae6314fb777192a419a247030f47`

Regenerate the asset from the extracted npm archive with esbuild 0.25.12.

```sh
esbuild package/lib/typescript.js --minify --target=es2020 --legal-comments=inline --outfile=typescript.min.js
sha256sum typescript.min.js
```
