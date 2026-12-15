#!/usr/bin/sh
# Run Ollama installed with custom prefix and Open WebUI installed to venv with pip. Also run Kokoro if it exists.
# $1 = stop|ollama. If "stop", stop serving and kill Open WebUI. If "ollama", Open WebUI is not started.
# $2 = default context size for Ollama, e.g. 8192. Optional.

ollama_path=/opt/ai_tools/ollama
openwebui_path=/opt/ai_tools/open-webui-venv
kokoro_path=/opt/programs/Kokoro-FastAPI
logsdir=~/.cache/local_llm_logs
scriptsdir=$(dirname "$(readlink -f "$0")")

mkdir -p $logsdir

if [ "$1" = "stop" ]
then
    pid=$(pgrep -f "$ollama_path/bin/ollama serve$")
    [ "$pid" ] && kill $pid
    pid=$(pgrep -f "$openwebui_path/bin/open-webui serve$")
    [ "$pid" ] && kill $pid
    pid=$(pgrep -f "Kokoro-FastAPI.*8880$")
    [ "$pid" ] && kill $pid
    exit 0
fi

ollama_env=""
[ "$2" ] && ollama_env="OLLAMA_CONTEXT_LENGTH=$2"
ollama_env="OLLAMA_FLASH_ATTENTION=1 $ollama_env" # Reduces memory size with bigger context.
ollama_env="OLLAMA_KV_CACHE_TYPE=q8_0 $ollama_env" # Halves the already processed tokens cache precisioncompared to the default (16).

if ! ps -ef | grep -q "$ollama_path/bin/ollama serve$"
then
    env $ollama_env LD_LIBRARY_PATH=$ollama_path/lib $ollama_path/bin/ollama serve > $logsdir/ollama.log 2>&1 &
    if command -v nc >/dev/null
    then
        while ! nc -z localhost 11434; do sleep 0.5; done
    else
        sleep 3
    fi
else
    echo "Ollama already running."
fi

[ "$1" = "ollama" ] && exit 0

if [ -e $kokoro_path ] && [ ! "$(pgrep -f "Kokoro-FastAPI.*8880$")" ]
then
    cd $kokoro_path
    ./start-cpu.sh $logsdir/kokoro.log 2>&1 &
fi

if ! ps -ef | grep "$openwebui_path/bin/open-webui serve$"
then
    . $openwebui_path/bin/activate
    # cd so that .webui_secret_key is read from ~
    cd ~
    $openwebui_path/bin/open-webui serve > $logsdir/openwebui.log 2>&1 &
    command -v notify-send >/dev/null && notify-send -h int:transient:1 "Click reload" -t 3000
fi

$scriptsdir/chromium.sh app "http://localhost:8080" &
