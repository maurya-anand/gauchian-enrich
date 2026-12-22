.PHONY: install uninstall check-tools install-env configure-transvar

ROOT_DIR := $(shell pwd)
ENV_NAME := ge-env
ANNO_DIR ?= $(ROOT_DIR)/anno
ANNO := $(abspath $(ANNO_DIR))
CONDA := $(shell command -v micromamba 2>/dev/null || command -v mamba 2>/dev/null || command -v conda 2>/dev/null)
ENV_PREFIX = $(shell $(CONDA) env list 2>/dev/null | awk -v n="$(ENV_NAME)" '$$NF ~ "/" n "$$" {print $$NF}' | head -1)
INSTALLED_ANNO = $(patsubst %/transvar.cfg,%,$(shell sed -n 's|^export TRANSVAR_CFG=||p' $(ENV_PREFIX)/etc/conda/activate.d/gauchian_enrich.sh 2>/dev/null))
TARGET_ANNO = $(if $(INSTALLED_ANNO),$(INSTALLED_ANNO),$(ANNO))

check-tools:
	@test -n "$(CONDA)" || { echo "Error: none of micromamba, mamba or conda is installed. See https://github.com/conda-forge/miniforge"; exit 1; }
	@command -v tar >/dev/null 2>&1 || { echo "Error: tar is not installed."; exit 1; }
	@command -v gunzip >/dev/null 2>&1 || { echo "Error: gunzip is not installed."; exit 1; }
	@echo "Using $(CONDA)."

install-env:
	@if [ -x "$(ENV_PREFIX)/bin/transvar" ]; then \
		echo "Environment $(ENV_NAME) already exists. Skipping."; \
	else \
		echo "Creating environment $(ENV_NAME) from container/requirements.yaml."; \
		$(CONDA) env create -y -n $(ENV_NAME) -f container/requirements.yaml; \
	fi

configure-transvar:
	@mkdir -p $(ANNO)
	@if [ -f $(ANNO)/hg38.fa ] && [ ! -f $(ANNO)/hg38.fa.gz ]; then \
		echo "File hg38.fa already exists. Skipping download."; \
	else \
		echo "Downloading genome reference: hg38."; \
		$(ENV_PREFIX)/bin/wget --no-check-certificate -O $(ANNO)/hg38.fa.gz https://hgdownload.soe.ucsc.edu/goldenpath/hg38/bigZips/hg38.fa.gz && gunzip -f $(ANNO)/hg38.fa.gz && rm -f $(ANNO)/hg38.fa.fai; \
	fi
	@if [ ! -f $(ANNO)/hg38.fa.fai ]; then \
		echo "Indexing genome reference: hg38."; \
		$(ENV_PREFIX)/bin/samtools faidx $(ANNO)/hg38.fa; \
	else \
		echo "File hg38.fa.fai already exists. Skipping indexing."; \
	fi
	@if [ -f $(ROOT_DIR)/transvardb/transvardb.tar.gz ]; then \
		echo "Extracting TransVar annotation: hg38."; \
		tar -xzf $(ROOT_DIR)/transvardb/transvardb.tar.gz -C $(ANNO)/; \
	fi
	@sed "s|/anno|$(ANNO)|g" $(ROOT_DIR)/container/transvar.cfg > $(ANNO)/transvar.cfg
	@mkdir -p $(ENV_PREFIX)/etc/conda/activate.d $(ENV_PREFIX)/etc/conda/deactivate.d
	@echo "export TRANSVAR_CFG=$(ANNO)/transvar.cfg" > $(ENV_PREFIX)/etc/conda/activate.d/gauchian_enrich.sh
	@echo "unset TRANSVAR_CFG" > $(ENV_PREFIX)/etc/conda/deactivate.d/gauchian_enrich.sh
	@echo "TransVar configured at $(ANNO)/transvar.cfg, exported as TRANSVAR_CFG when $(ENV_NAME) is active."
	@chmod a+x $(ROOT_DIR)/bin/gauchian_enrich
	@ln -sf $(ROOT_DIR)/bin/gauchian_enrich $(ENV_PREFIX)/bin/gauchian_enrich
	@echo "Linked gauchian_enrich into $(ENV_PREFIX)/bin."
	@echo "Setup completed successfully."
	@echo "To use the utility, activate the environment and run it:"
	@echo "   conda activate $(ENV_NAME)"
	@echo "   gauchian_enrich --help"
	@echo "Or run it without activating:"
	@echo "   $(notdir $(CONDA)) run -n $(ENV_NAME) gauchian_enrich --help"

install: check-tools install-env configure-transvar

uninstall:
	@if [ -f $(HOME)/.transvar.cfg ] && cmp -s $(HOME)/.transvar.cfg $(TARGET_ANNO)/transvar.cfg; then \
		echo "Removing ~/.transvar.cfg, left by an older install of this tool."; \
		rm -f $(HOME)/.transvar.cfg; \
	elif [ -f $(HOME)/.transvar.cfg ]; then \
		echo "Keeping ~/.transvar.cfg: this tool did not write it."; \
	fi
	@if [ -d $(TARGET_ANNO) ]; then \
		echo "Removing the reference and annotation database from $(TARGET_ANNO)."; \
		rm -f $(TARGET_ANNO)/hg38.fa $(TARGET_ANNO)/hg38.fa.fai $(TARGET_ANNO)/hg38.fa.gz $(TARGET_ANNO)/transvar.cfg; \
		rm -f $(TARGET_ANNO)/hg38.*.transvardb*; \
		rmdir $(TARGET_ANNO) 2>/dev/null || echo "Keeping $(TARGET_ANNO): it holds files make install did not create."; \
	else \
		echo "No $(TARGET_ANNO) to remove."; \
	fi
	@if [ -x "$(ENV_PREFIX)/bin/transvar" ]; then \
		echo "Removing environment $(ENV_NAME)."; \
		$(CONDA) env remove -y -n $(ENV_NAME); \
	else \
		echo "Environment $(ENV_NAME) not found. Skipping."; \
	fi
	@echo "Uninstall completed. The conda installation itself is untouched."
