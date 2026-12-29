FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    CONFIG_FILE=/app/cpu_maintainer.conf \
    LOG_FILE=/var/log/cpu_maintainer.log

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY cpu_maintainer.py cpu_maintainer.conf ./

CMD ["python3", "/app/cpu_maintainer.py"]
