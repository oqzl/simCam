# Third-Party Notices

This project incorporates third-party open-source components as listed below.

## FauxCam

- **Repository**: https://github.com/mkemalgokce/fauxcam
- **Commit**: `aaa152ed0c07f79dff14945bcd38ddb25dbe5ed9`
- **Included files**: `Guest/*`, `Shared/faux_wire.h`
- **License**: MIT License
- **Local modifications**:
  - `Guest/SessionSwizzle.m`: Extended for manual-connection `AVCaptureVideoPreviewLayer` apps (such as `thinCam`) by returning a synthetic `FauxCaptureInputPort` from `-[AVCaptureDeviceInput ports]`, persisting `videoRotationAngle` on `FauxCaptureConnection`, and swizzling `initWithSessionWithNoConnection:`, `connection`, `isPreviewing` (with KVO notifications on `"previewing"`), and `layerRectConvertedFromMetadataOutputRect:` on `AVCaptureVideoPreviewLayer`.

```text
MIT License

Copyright (c) 2026 Mustafa Kemal Gökçe

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
