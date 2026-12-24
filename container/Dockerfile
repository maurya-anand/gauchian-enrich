FROM mambaorg/micromamba:1.5.8

COPY --chown=$MAMBA_USER:$MAMBA_USER container/requirements.yaml /tmp/env.yaml

RUN micromamba install -y -n base -f /tmp/env.yaml && \
    micromamba clean --all --yes && \
    rm -rf /opt/conda/pkgs

ENV PATH="/opt/conda/bin:$PATH"

USER root

COPY container/transvar.cfg /anno/transvar.cfg
COPY transvardb/transvardb.tar.gz /tmp/

RUN tar -xzf /tmp/transvardb.tar.gz -C /anno && \
    rm /tmp/transvardb.tar.gz

RUN wget --no-check-certificate -O /anno/hg38.fa.gz https://hgdownload.soe.ucsc.edu/goldenpath/hg38/bigZips/hg38.fa.gz && \
    gunzip /anno/hg38.fa.gz && \
    samtools faidx /anno/hg38.fa

COPY bin/gauchian_enrich /usr/local/bin/gauchian_enrich

COPY example /example

RUN chmod a+rx /usr/local/bin/gauchian_enrich

ENV TRANSVAR_CFG=/anno/transvar.cfg

USER $MAMBA_USER
