ARG BASE_IMAGE="garenleeasa/lsglang@sha256:57c9709c4744365ea3e9593194512cf6134f67e321441549a8c1f748eedbc0e6"
FROM ${BASE_IMAGE}

ARG LSGLANG_WHEEL_URL="https://github.com/guqiong96/Lsglang/releases/download/lsglang-v1.4.15/lsglang-1.4.15-py3-none-any.whl"
ARG LSGLANG_WHEEL_SHA256="ddc1a339fc8a9153fa96380dd2f0b036d32b1ea32fbe752bd7c27a4c6912aba2"

LABEL org.opencontainers.image.source="https://github.com/TomPython/GLM5.3-Flash" \
      org.opencontainers.image.revision="3c1425f685c55cabef89b9fece791039c4a72043" \
      org.opencontainers.image.version="lsglang-v1.4.15" \
      org.opencontainers.image.description="GLM-5.3-Flash SM89 CPU-GPU heterogeneous serving runtime"

USER root
ADD --checksum=sha256:${LSGLANG_WHEEL_SHA256} \
    ${LSGLANG_WHEEL_URL} \
    /opt/glm53/lsglang-1.4.15-py3-none-any.whl
RUN /root/miniconda3/bin/python -m pip install --no-deps --force-reinstall \
      /opt/glm53/lsglang-1.4.15-py3-none-any.whl \
    && /root/miniconda3/bin/python -c \
      "import importlib.metadata as m; assert m.version('lsglang') == '1.4.15'; print('lsglang='+m.version('lsglang'))"
