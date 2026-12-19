# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake

DESCRIPTION="Audio spectral analysis (waveform visualiser) source plugin for OBS Studio"
HOMEPAGE="https://github.com/phandasm/waveform"

# deps/cpu_features is a git submodule, so it is missing from the release
# tarball. Fetch the exact commit upstream pins for this tag (used for runtime
# CPU detection by the x86 SIMD code paths). Bump CPU_FEATURES_COMMIT together with PV: see
# https://api.github.com/repos/phandasm/waveform/contents/deps/cpu_features?ref=v${PV}
CPU_FEATURES_COMMIT="044ec8c0f785895d312b6c37845ec5d8811c6406"

SRC_URI="
	https://github.com/phandasm/waveform/archive/refs/tags/v${PV}.tar.gz -> ${P}.tar.gz
	https://github.com/google/cpu_features/archive/${CPU_FEATURES_COMMIT}.tar.gz
		-> cpu_features-${CPU_FEATURES_COMMIT:0:8}.tar.gz
"
S="${WORKDIR}/waveform-${PV}"

LICENSE="GPL-3+ Apache-2.0"
SLOT="0"
KEYWORDS="~amd64"

DEPEND="
	>=media-video/obs-studio-30.0
	sci-libs/fftw:3.0=
"
RDEPEND="${DEPEND}"

src_prepare() {
	# Use system FFTW rather than the bundled copy.
	rm -r deps/fftw-3.3.11 || die

	rmdir deps/cpu_features || die
	mv "${WORKDIR}/cpu_features-${CPU_FEATURES_COMMIT}" deps/cpu_features || die

	cmake_src_prepare
}

src_configure() {
	local mycmakeargs=(
		# Install to ${libdir}/obs-plugins and /usr/share/obs/obs-plugins/waveform
		# instead of ~/.config/obs-studio/plugins.
		-DPACKAGED_INSTALL=ON
		-DBUILTIN_FFTW=OFF
		-DSTATIC_FFTW=OFF
		# cmake.eclass defaults this to ON; upstream relies on OFF so the
		# bundled cpu_features is linked statically into waveform.so.
		-DBUILD_SHARED_LIBS=OFF
		# Stop cpu_features trying to download googletest at configure time.
		-DBUILD_TESTING=OFF
		-DENABLE_X86_SIMD=ON
	)

	cmake_src_configure
}
