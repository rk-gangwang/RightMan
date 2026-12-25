# Built-in new-file templates — provenance

This directory contains 12 blank source templates for 右键侠 RightMan. They are
data only; the app copies the chosen template verbatim when creating a new
document.

| File | Origin |
|---|---|
| `builtin.txt`, `builtin.rtf`, `builtin.xml`, `builtin.markdown` | Generated for this project as minimal valid text documents. |
| `builtin.word`, `builtin.excel`, `builtin.ppt` | Generated for this project with python-docx, XlsxWriter and python-pptx. The presentation has one empty slide; the other documents contain no body content. |
| `builtin.pages`, `builtin.numbers`, `builtin.keynote` | Byte copies of the blank fixtures in `data/blanks/blank.{pages,numbers,key}` from https://github.com/den-frie-vilje/cupertino-files (commit `3fe15ebd4ae23ec1d5b9bcb58839a7daed3134ec`), MIT licence © 2026 Ole Kristensen. Full licence text: `docs/licenses/cupertino-files-MIT.txt`. |
| `builtin.ai` | Original blank single-page PDF file generated for this project with pypdf; PDF-compatible `.ai`. |
| `builtin.psd` | Original blank white 595×842 RGB Photoshop document converted from PNG by macOS `sips`. |

WPS Office templates (`wps`, `et`, `dps`) are not included. The blank files in
the internal development build came from a locally installed copy of WPS
Office and the project does not have permission to redistribute them. The
public edition therefore omits those three template files and their default
new-file entries; users can still add their own template files in Settings.

No template contains macros or scripts. Creation copies the template bytes
verbatim and creates a brand-new file with mode 0644; templates are never
modified or executed.
