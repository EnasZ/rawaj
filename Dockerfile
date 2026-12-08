# syntax=docker/dockerfile:1
#
# BizFlow central backend (FastAPI + psycopg2).
#
# The app package lives in backend/app and uses relative imports
# (`from .config import ...`), so the container's working directory is
# /app/backend and the module path is `app.main:app`. `run_migrations()` looks
# for ../migrations relative to app/, which resolves to /app/backend/migrations
# after the copy below.

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app/backend

# Non-root user. Created before the copy so the files can be owned by it.
RUN groupadd --system app \
 && useradd --system --gid app --home-dir /app --shell /usr/sbin/nologin app

# Dependencies first so a code change does not invalidate the wheel layer.
COPY backend/requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=app:app backend/ ./

USER app

# Railway, Render and Fly all inject PORT. Default to 8000 for `docker run`.
ENV PORT=8000
EXPOSE 8000

# No secrets are baked in: every BIZFLOW_* value comes from the platform's
# environment at run time.
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT} --proxy-headers --forwarded-allow-ips='*'"]
