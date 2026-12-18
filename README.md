# Swift-Typography

The typography engine of the Swift diagram family: reading OpenType tables,
shaping, measuring and rendering text. Font files come from
[Swift-Fonts](https://github.com/ThorFuchs/Swift-Fonts); this package holds
logic only.

Typographic specimens (font maps, brand tables, type scales) are an engine of
their own and live in
[Swift-Typography-Graphics](https://github.com/ThorFuchs/Swift-Typography-Graphics),
which depends on this package.

## Place in the dependency graph

```
Swift-Fonts ─→ Swift-Typography ─┐
               Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

## Status

Scaffold: `FontReference` names a face of a vendored family and resolves it
against Swift-Fonts' manifest.
