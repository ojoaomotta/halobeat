# Lumn for Windows (Personal Edition)

Reconstrução nativa do **Lumn** para **Windows 10 / 11** (.NET 8 WPF + SkiaSharp + NAudio WASAPI Loopback + Windows SMTC).

## Recursos
- **Iluminação ambiente nas bordas da tela:** arco luminoso com giro *ease-in-out* sincronizado às batidas reais (BPM), totalmente transparente a cliques (`WS_EX_TRANSPARENT`) e com suporte a múltiplos monitores.
- **Áudio em tempo real sem permissões:** captura local via **WASAPI Loopback** + FFT de 1024 amostras.
- **Integração universal de música (SMTC):** reconhece automaticamente **Spotify, Apple Music, YouTube Music, Chrome, Edge e Media Player**, extrai cores Primary (60%) / Secondary (40%) da capa e busca letras sincronizadas via **LRCLIB**.
- **Bandeja do sistema (System Tray):** rodas de cor HSV interativas, seletor de monitores, *Keep screen awake* e opção **Start Lumn with Windows**.

## Como gerar o `Lumn.exe` no Windows
1. Instale o **.NET 8 SDK** (caso ainda não tenha): https://dotnet.microsoft.com/download/dotnet/8.0
2. Copie a pasta `Lumn-Windows` para o PC com Windows.
3. Dê um duplo clique em **`build_windows.bat`** (ou rode `.\build_windows.ps1` no PowerShell).
4. O executável standalone será gerado em **`dist\Lumn.exe`** — basta abrir (e ativar *Start Lumn with Windows* nos ajustes se quiser iniciar junto com o PC).
