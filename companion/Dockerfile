# Heatline Discord bot
FROM python:3.12-slim

WORKDIR /app
COPY requirements-bot.txt .
RUN pip install --no-cache-dir -r requirements-bot.txt

COPY heatline_companion ./heatline_companion
COPY bot ./bot
COPY assets ./assets

ENV DATA_DIR=/data \
    PORT=8787 \
    HEATLINE_LANG=de \
    PYTHONUNBUFFERED=1
VOLUME /data
EXPOSE 8787

HEALTHCHECK --interval=60s --timeout=5s --start-period=20s \
    CMD python -c "import urllib.request,os; urllib.request.urlopen('http://127.0.0.1:%s/health' % os.environ.get('PORT','8787'), timeout=4)"

CMD ["python", "bot/main.py"]
