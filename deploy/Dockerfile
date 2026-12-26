FROM python:3.13-slim
WORKDIR /app
COPY server/online_server.py /app/online_server.py
RUN mkdir /data && chown 10001:10001 /data
USER 10001:10001
EXPOSE 8080
CMD ["python", "-u", "/app/online_server.py", "--host", "0.0.0.0", "--port", "8080", "--database", "/data/mailbox.sqlite3"]
