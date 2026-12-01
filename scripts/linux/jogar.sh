#!/bin/bash
# FIFA Street 2 no Linux/SteamOS: abre o mesmo FIFAStreet2.exe do Windows pelo Proton (Direct3D 12 pelo vkd3d-proton,
# som pelo XAudio2 do wine). Vai na raiz do pacote, ao lado do exe; o launcher roda "bash jogar.sh".
# Na primeira vez o próprio jogo compila o código dele (compiler/clang.exe, também pelo Proton): leva alguns minutos.
# O prefixo do wine fica em proton/, criado uma vez pelo script do Proton (que põe nele o vkd3d-proton e o DXVK) e
# atualizado quando o Proton muda de versão. Saída do wine em logs/proton.log.
# Variáveis: OTX_WINE (o wine a usar), OTX_COMPAT (a pasta do prefixo).
R=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$R/logs"
LOG=$R/logs/proton.log
erro() { echo "[jogar] ERRO: $*" | tee -a "$LOG" >&2; exit 1; }

# o wine de um Proton (o mais novo instalado); o script "proton" fica três pastas acima do wine
achar_wine() {
    [ -n "${OTX_WINE:-}" ] && [ -x "$OTX_WINE" ] && { echo "$OTX_WINE"; return; }
    local w
    for w in $(ls -dt "$HOME"/.local/share/Steam/compatibilitytools.d/*/files/bin/wine \
                      "$HOME"/.steam/steam/compatibilitytools.d/*/files/bin/wine \
                      "$HOME"/.local/share/Steam/steamapps/common/Proton*/files/bin/wine \
                      "$HOME"/.steam/steam/steamapps/common/Proton*/files/bin/wine \
                      "$HOME"/.var/app/com.valvesoftware.Steam/.local/share/Steam/compatibilitytools.d/*/files/bin/wine \
                      "$HOME"/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Proton*/files/bin/wine \
                      /usr/share/steam/compatibilitytools.d/*/files/bin/wine 2>/dev/null); do
        [ -x "$w" ] && { echo "$w"; return; }
    done
}
W=$(achar_wine)
[ -n "$W" ] || erro 'nenhum Proton achado. Na Steam, instale o "Proton Experimental" (ou o GE-Proton), abra a Steam uma vez e tente de novo. (Quem já tem um wine com o vkd3d-proton pode apontar OTX_WINE para ele.)'
[ -f "$R/FIFAStreet2.exe" ] || erro "falta o FIFAStreet2.exe em $R (extraia o pacote inteiro de novo)"
P=$(dirname "$(dirname "$(dirname "$W")")")/proton

export STEAM_COMPAT_DATA_PATH=${OTX_COMPAT:-$R/proton}
export STEAM_COMPAT_CLIENT_INSTALL_PATH=${STEAM_COMPAT_CLIENT_INSTALL_PATH:-$HOME/.local/share/Steam}
mkdir -p "$STEAM_COMPAT_DATA_PATH"
# o prefixo: criado pelo script do Proton, e de novo quando o Proton muda de versão (o Experimental se atualiza na
# mesma pasta); a versão da última vez fica em otx_proton (o marcador dos ports Otavix)
V=$(cat "$(dirname "$P")/version" 2>/dev/null)
if [ -x "$P" ] && { [ ! -d "$STEAM_COMPAT_DATA_PATH/pfx/drive_c" ] || [ "$(cat "$STEAM_COMPAT_DATA_PATH/otx_proton" 2>/dev/null)" != "$V" ]; }; then
    echo "[jogar] preparando o prefixo do Proton ($V)" >> "$LOG"
    "$P" run cmd.exe /c exit >> "$LOG" 2>&1 && printf '%s' "$V" > "$STEAM_COMPAT_DATA_PATH/otx_proton"
fi
if [ -d "$STEAM_COMPAT_DATA_PATH/pfx/drive_c" ]; then
    export WINEPREFIX=$STEAM_COMPAT_DATA_PATH/pfx
else
    [ -x "$P" ] && erro "o Proton não conseguiu criar o prefixo em $STEAM_COMPAT_DATA_PATH (veja $LOG)"
    # um wine que não é de um Proton (OTX_WINE): um prefixo simples; o Direct3D 12 depende do vkd3d dele
    export WINEPREFIX=$R/proton/wineprefix
    mkdir -p "$WINEPREFIX"
fi
# o Direct3D 12 e o DXGI do vkd3d-proton (os do prefixo), não os do wine
export WINEDEBUG=${WINEDEBUG:--all} WINEDLLOVERRIDES=${WINEDLLOVERRIDES:-d3d12,d3d12core,dxgi=n,b}
# a pasta do pacote é a atual: um game_path do launcher ("/home/...") é lido pelo wine no mesmo disco (Z:)
cd "$R" || exit 1
echo "[jogar] $(date '+%F %T') wine: $W" >> "$LOG"
exec "$W" FIFAStreet2.exe "$@" >> "$LOG" 2>&1
