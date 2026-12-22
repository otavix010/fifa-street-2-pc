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

# o wine de um Proton; o script "proton" fica três pastas acima do wine. Reports 1586/1587 (06/12, gerador do GoW
# Ascension): o laço antigo, "for w in $(ls -dt ...)", partia nos espaços os Protons da Steam ("Proton - Experimental",
# "Proton 11.0", "Proton Hotfix"), que nunca eram achados, e um GE-Proton 6.21 velho acabava escolhido. Agora, só com
# wine 7 ou mais novo (pelo "wine --version"): o de compatibilitytools.d (GE-Proton e afins) mais recente, como antes;
# senão o Proton da Steam de wine mais novo (no empate, o build mais novo). O OTX_WINE vale como está.
WINE_MIN=7
wine_major() { "$1" --version 2>/dev/null | sed -n 's/^wine-\([0-9][0-9]*\).*/\1/p' | head -1; }
candidatos_wine() {   # "grupo caminho" por linha
    local w
    for w in "$HOME"/.local/share/Steam/compatibilitytools.d/*/files/bin/wine \
             "$HOME"/.steam/steam/compatibilitytools.d/*/files/bin/wine \
             "$HOME"/.var/app/com.valvesoftware.Steam/.local/share/Steam/compatibilitytools.d/*/files/bin/wine \
             /usr/share/steam/compatibilitytools.d/*/files/bin/wine; do
        [ -x "$w" ] && printf '1 %s\n' "$w"
    done
    for w in "$HOME"/.local/share/Steam/steamapps/common/Proton*/files/bin/wine \
             "$HOME"/.steam/steam/steamapps/common/Proton*/files/bin/wine \
             "$HOME"/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Proton*/files/bin/wine; do
        [ -x "$w" ] && printf '2 %s\n' "$w"
    done
}
achar_wine() {
    [ -n "${OTX_WINE:-}" ] && [ -x "$OTX_WINE" ] && { echo "$OTX_WINE"; return; }
    local g w m t melhor='' mg=9 mm=-1 mt=0 qualquer=''
    while read -r g w; do
        [ -n "$w" ] || continue
        qualquer=${qualquer:-$w}
        m=$(wine_major "$w"); m=${m:-0}
        [ "$m" -ge "$WINE_MIN" ] || continue
        # o build: o 1º campo do arquivo version do Proton (data do build); sem ele, a data do arquivo
        t=$(cut -d' ' -f1 "$(dirname "$(dirname "$(dirname "$w")")")/version" 2>/dev/null)
        case "$t" in ''|*[!0-9]*) t=$(stat -c %Y "$w" 2>/dev/null || echo 0) ;; esac
        [ "$g" = 1 ] && { m=0; t=$(stat -c %Y "$w" 2>/dev/null || echo 0); }   # grupo 1: o mais recente, como antes
        if [ "$g" -lt "$mg" ] || { [ "$g" -eq "$mg" ] && { [ "$m" -gt "$mm" ] || { [ "$m" -eq "$mm" ] && [ "$t" -gt "$mt" ]; }; }; }; then
            melhor=$w; mg=$g; mm=$m; mt=$t
        fi
    done < <(candidatos_wine)
    echo "${melhor:-$qualquer}"
}
W=$(achar_wine)
[ -n "$W" ] || erro 'nenhum Proton achado. Na Steam, instale o "Proton Experimental" (ou o GE-Proton), abra a Steam uma vez e tente de novo. (Quem já tem um wine com o vkd3d-proton pode apontar OTX_WINE para ele.)'
# só um Proton antigo (não havia outro): diz o que foi achado e o que instalar
if [ "$W" != "${OTX_WINE:-}" ]; then
    m=$(wine_major "$W")
    [ "${m:-0}" -ge "$WINE_MIN" ] || erro "só achei Proton antigo demais ($("$W" --version 2>/dev/null || echo '?') em $W; precisa do wine $WINE_MIN ou mais novo). Na Steam, instale o \"Proton Experimental\" (Biblioteca > Ferramentas) ou um GE-Proton recente e abra o jogo de novo; ou defina OTX_WINE com o caminho de um wine novo."
fi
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
# o Direct3D 12 e o DXGI do vkd3d-proton (os do prefixo), não os do wine. Um WINEDLLOVERRIDES herdado (opções de
# inicialização da Steam, plugins do Modo Jogo) é mantido, com os nossos no fim, que valem sobre os dele: só com o herdado,
# o d3d12.dll do wine entrava no lugar do vkd3d-proton e o jogo ficava sem Direct3D 12 (report 1676)
[ -n "${WINEDLLOVERRIDES:-}" ] && echo "[jogar] WINEDLLOVERRIDES herdado: $WINEDLLOVERRIDES" >> "$LOG"
export WINEDEBUG=${WINEDEBUG:--all} WINEDLLOVERRIDES="${WINEDLLOVERRIDES:+$WINEDLLOVERRIDES;}d3d12,d3d12core,dxgi=n,b"
# a pasta do pacote é a atual: um game_path do launcher ("/home/...") é lido pelo wine no mesmo disco (Z:)
cd "$R" || exit 1
echo "[jogar] $(date '+%F %T') wine: $W" >> "$LOG"
exec "$W" FIFAStreet2.exe "$@" >> "$LOG" 2>&1
