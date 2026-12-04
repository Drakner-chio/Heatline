FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY *.py ./
COPY assets ./assets
ENV DATA_DIR=/data PORT=8787 PYTHONUNBUFFERED=1
VOLUME /data
EXPOSE 8787
CMD ["python", "bot.py"]
