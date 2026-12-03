# CommPortHandler automatic serial detector

This is a compatibility replacement for the legacy CommPortHandler.MyComm ActiveX control used by WS.exe. It preserves the observed MyComm CLSID, _MyComm dispatch IID, property DISPIDs, and outgoing event IID / DISPIDs.

When the legacy application sets OpenPort = True, the replacement tries available COM ports and common RS-232 formats, including 8N1 and 7E1 / 7O1 candidates. It reads passive serial output, emits the original Getdata and GetWeight events, and only publishes a weight after three consistent parsed samples.

The component is built as a 32-bit OCX for the legacy VB6 application. The build produces a separate OCX artifact; it does not overwrite the original executable or the repository's main branch. Hardware validation is still required on the target Windows computer because the uploaded files do not include a physical RS-232 capture.