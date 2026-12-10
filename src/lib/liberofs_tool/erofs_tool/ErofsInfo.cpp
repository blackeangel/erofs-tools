#include <algorithm>
#include <format>
#include <iterator>
#include <string_view>
#include <erofs/internal.h>
#include <erofs/xattr.h>

#include "LogBase.h"
#include "erofs/ErofsInfo.h"

namespace skkk::erofs {
	ErofsInfo::ErofsInfo(const ExtractConfig &config)
		: config(config),
		  path(config.getImagePath()) {
	}

	ErofsInfo::~ErofsInfo() {
		erofs_dev_close(&erofsSbi);
	}

	const ExtractConfig &ErofsInfo::getConfig() const {
		return config;
	}

	const std::string &ErofsInfo::getPath() const {
		return path;
	}

	erofs_sb_info &ErofsInfo::getErofsSbi() {
		return erofsSbi;
	}

	bool ErofsInfo::isFeatureCompat(uint32_t flag) const {
		return featureCompat & flag;
	}

	bool ErofsInfo::isFeatureIncompat(uint32_t flag) const {
		return featureIncompat & flag;
	}

	time_t ErofsInfo::getBuildTime() const {
		return buildTime;
	}

	const std::string &ErofsInfo::getBuildTimeStr() const {
		return buildTimeStr;
	}

	const std::string &ErofsInfo::getUuid() const {
		return uuid;
	}

	bool ErofsInfo::isXattrInodeDigest() const {
		return xattrInodeDigest;
	}

	std::string ErofsInfo::getMkfsCompressOptions() const {
		// regular algorithms by their on-disk id, see enum z_erofs_compression_algs
		static constexpr const char *algNames[] = {"lz4hc", "lzma", "deflate", "zstd"};
		static_assert(std::size(algNames) == Z_EROFS_COMPRESSION_CRYPTO);

		std::string algs;
		const unsigned int mask = isFeatureIncompat(EROFS_FEATURE_INCOMPAT_COMPR_CFGS)
			                          ? erofsSbi.available_compr_algs
			                          : 1U << Z_EROFS_COMPRESSION_LZ4;
		for (unsigned int id = 0; id < Z_EROFS_COMPRESSION_ONDISK_MAX; ++id) {
			if (!(mask & (1U << id))) continue;

			std::string alg;
			if (const char *name = z_erofs_crypto_slot_name(&erofsSbi, id)) {
				// Amlogic crypto/eamfc (Zstandard payload) may sit in any of the
				// slots 2 and 4..15. Spell the slot out unless it is the default
				// one of that name, i.e. 2 for "eamfc" and 4 for "crypto".
				const unsigned int defaultSlot = std::string_view{name} == "crypto"
					                                 ? Z_EROFS_COMPRESSION_CRYPTO
					                                 : Z_EROFS_COMPRESSION_DEFLATE;
				alg = id == defaultSlot ? std::string{name} : std::format("{},slot={}", name, id);
			} else if (id < std::size(algNames)) {
				alg = algNames[id];
			} else {
				// unknown algorithm: erofs-utils refuses such images when
				// the superblock is read, so this is not expected to happen
				continue;
			}
			if (!algs.empty()) algs += ':';
			algs += alg;
		}
		// no (known) algorithm recorded: keep the historical default
		if (algs.empty()) algs = "lz4hc";

		std::string options = "-z" + algs + " ";
		if (isFeatureIncompat(EROFS_FEATURE_INCOMPAT_BIG_PCLUSTER)) {
			// the maximum pcluster size lives in the LZ4 and in the crypto
			// config, both of which mkfs fills from the same -C value
			unsigned int pclusterBlks = 0;
			if ((mask & (1U << Z_EROFS_COMPRESSION_LZ4)) && erofsSbi.lz4.max_pclusterblks)
				pclusterBlks = erofsSbi.lz4.max_pclusterblks;
			if (erofsSbi.crypto_algs && erofsSbi.crypto_pclusterblks)
				pclusterBlks = std::max<unsigned int>(pclusterBlks, erofsSbi.crypto_pclusterblks);
			// some images leave it at zero, the effective size is then 16K
			if (!pclusterBlks) pclusterBlks = 4;
			options += std::format("-C {} ", pclusterBlks * erofs_blksiz(&erofsSbi));
		}
		return options;
	}

	void uuid_unparse_lower(const unsigned char *buf, std::string &uuid) {
		uuid.resize(36);
		sprintf(uuid.data(), "%04x%04x-%04x-%04x-%04x-%04x%04x%04x",
		        (buf[0] << 8) | buf[1],
		        (buf[2] << 8) | buf[3],
		        (buf[4] << 8) | buf[5],
		        (buf[6] << 8) | buf[7],
		        (buf[8] << 8) | buf[9],
		        (buf[10] << 8) | buf[11],
		        (buf[12] << 8) | buf[13],
		        (buf[14] << 8) | buf[15]);
	}

	bool ErofsInfo::initVerifyXattrDigests() {
		char *ishare = erofs_xattr_get_ishare_prefix(&erofsSbi);
		if (IS_ERR(ishare)) {
			int err = PTR_ERR(ishare);
			if (config.verifyXattrDigests)
				LOGCE("failed to get ishare prefix: {}", strerror(err));
			goto out;
		}

		if (!ishare) {
			if (config.verifyXattrDigests) {
				LOGCE("image has no inode digest xattrs (was --xattr-inode-digest used during mkfs?)");
				return false;
			}
			goto out;
		}

		xattrInodeDigest = true;
		if (config.verifyXattrDigests) {
			config.digestXattrName = ishare;
		}
		free(ishare);

	out:
		return true;
	}

	bool ErofsInfo::initErofsFile() {
		int ret = 0, err = 0;

		erofsSbi.bdev.offset = config.getOffset();
		ret = erofs_dev_open(&erofsSbi, path.c_str(), O_RDONLY);
		if (ret) {
			LOGCE("failed to open '{}'", path);
			goto exit;
		}

		ret = erofs_read_superblock(&erofsSbi);
		if (ret) {
			LOGCE("failed to read superblock");
			goto exit_dev_close;
		}

		featureCompat = le32_to_cpu(erofsSbi.feature_compat);
		featureIncompat = le32_to_cpu(erofsSbi.feature_incompat);
		buildTime = erofsSbi.epoch + erofsSbi.build_time;
		buildTimeStr = ctime(&buildTime);
		uuid_unparse_lower(erofsSbi.uuid, uuid);

		if (!initVerifyXattrDigests()) {
			goto exit_dev_close;
		}
		return true;

	exit_dev_close:
		erofs_dev_close(&erofsSbi);
	exit:
		return false;
	}

	bool ErofsInfo::initErofsInfo() {
		if (!initErofsFile()) goto out;
		return true;
	out:
		LOGCE("Failed to initialize erofs info");
		return false;
	}
}
