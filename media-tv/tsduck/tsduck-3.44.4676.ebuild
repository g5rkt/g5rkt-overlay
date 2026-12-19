# Copyright 2024-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit udev

DESCRIPTION="MPEG Transport Stream Toolkit"
HOMEPAGE="https://tsduck.io"

# Upstream tags are v<major>.<minor>-<commit>, e.g. v3.44-4676.
# Ebuild PV uses dots: 3.44.4676
MY_PV="${PV%.*}-${PV##*.}"
S="${WORKDIR}/tsduck-${MY_PV}"

SRC_URI="https://github.com/tsduck/tsduck/archive/refs/tags/v${MY_PV}.tar.gz -> ${P}.tar.gz"

LICENSE="BSD-2"
# Releases are slotted so that a given version can be kept for reproducible
# analysis. Each slot lives under its own prefix.
SLOT="$(ver_cut 1-2)"
TSDUCK_PREFIX="/usr/lib/tsduck/${SLOT}"
KEYWORDS="~amd64"

# Most optional features default ON to match upstream defaults.
# dektec/vatek need vendor SDKs; these and doc/hides/java/libedit default OFF.
IUSE="+curl dektec doc hides +hwaccel java libedit +openssl +python +rist +smartcard +srt vatek +zlib"
# The unit tests need network access, and abort without it.
RESTRICT="test"

RDEPEND="
	curl? ( net-misc/curl:= )
	java? ( virtual/jre:* )
	libedit? ( dev-libs/libedit )
	openssl? ( dev-libs/openssl:= )
	python? ( dev-lang/python:* )
	rist? ( net-libs/librist )
	smartcard? ( sys-apps/pcsc-lite )
	srt? ( net-libs/srt:= )
	vatek? ( virtual/libusb:1 )
	zlib? ( virtual/zlib:= )
"

DEPEND="${RDEPEND}
	java? ( virtual/jdk:* )
"

BDEPEND="
	dev-lang/python:*
	doc? (
		dev-ruby/asciidoctor
		dev-ruby/rouge
	)
"

# The same make flags must be used in every phase, so collect them once in a
# local array via this helper (call with nameref).
_tsduck_makeargs() {
	local -n _ref=${1}
	local prefix="${EPREFIX}${TSDUCK_PREFIX}"
	_ref=(
		SYSPREFIX="${prefix}"
		USRLIBDIR="${prefix}/$(get_libdir)"
		NOGITHUB=1
		NOTEST=1
		NOSTATIC=1
		# Leave stripping to Portage.
		STRIP=true
		# CXXFLAGS/LDFLAGS are rebuilt from scratch by make-config.sh, so pass the
		# user's flags through the variables it does honour. Upstream's warning
		# set, including -Werror, is deliberately left in place.
		CXXFLAGS_OPTIMIZE="${CXXFLAGS} -fno-strict-aliasing"
		# All slots use the same library names, so each one needs an rpath to
		# its own directory instead of an entry in ld.so.conf.
		LDFLAGS_EXTRA="${LDFLAGS} -Wl,-rpath,${prefix}/$(get_libdir)"
	)
	use curl      || _ref+=( NOCURL=1 )
	use dektec    || _ref+=( NODEKTEC=1 )
	use doc       || _ref+=( NODOC=1 )
	use hides     || _ref+=( NOHIDES=1 )
	use hwaccel   || _ref+=( NOHWACCEL=1 )
	use java      || _ref+=( NOJAVA=1 )
	use libedit   || _ref+=( NOEDITLINE=1 )
	use openssl   || _ref+=( NOOPENSSL=1 )
	use python    || _ref+=( NOPYTHON=1 )
	use rist      || _ref+=( NORIST=1 )
	use smartcard || _ref+=( NOPCSC=1 )
	use srt       || _ref+=( NOSRT=1 )
	use vatek     || _ref+=( NOVATEK=1 )
	use zlib      || _ref+=( NOZLIB=1 )
}

src_prepare() {
	default

	# Makefile.inc passes every make variable to make-config.sh as NAME='VALUE'.
	# Portage exports PORTAGE_COLOR_* with literal values such as $'\E[31;01m':
	# the embedded quotes end the quoting early and expose the semicolon to the
	# shell, which breaks the command. Exclude those variables. 3.46 does not
	# need this.
	sed -i '/^_EXCLUDES/s/$/ PORTAGE_%/' Makefile.inc || die
	grep -q 'PORTAGE_%' Makefile.inc \
		|| die "failed to patch _EXCLUDES in Makefile.inc"

	# Replace the hardcoded system directories with the ones of this slot. This
	# stops a slot from loading the plugins or tables of another version, and
	# lets applications which use the libraries find the matching files.
	local prefix="${EPREFIX}${TSDUCK_PREFIX}"
	local libdir="${prefix}/$(get_libdir)"
	local -A edits=(
		[src/libtscore/system/tsFileUtils.cpp]="s|u\"/usr\"|u\"${prefix}\"|"
		[src/libtscore/system/tsApplicationSharedLibrary.cpp]="s|u\"/usr/lib64|u\"${prefix}/lib64|"
		[src/libtsduck/python/tsduck.py]="s|ctypes.util.find_library('tsduck')|'${libdir}/libtsduck.so'|"
		[src/libtsduck/java/src/io/tsduck/NativeLibrary.java]="s|/usr/local/lib:/usr/lib:/usr/lib64|${libdir}|"
	)
	local file
	for file in "${!edits[@]}"; do
		sed -i "${edits[${file}]}" "${file}" || die
		grep -qF "${prefix}" "${file}" || die "failed to set the prefix in ${file}"
	done

	# Give applications built with pkg-config or tsconfig an rpath to this slot,
	# and make tsconfig work through its versioned symbolic link.
	sed -i 's|^Libs: -L${libdir}|& -Wl,-rpath,${libdir}|' \
		src/libtscore/config/tscore.pc src/libtsduck/config/tsduck.pc || die
	sed -i -e 's|lopt="-L$lib"|lopt="-L$lib -Wl,-rpath,$lib"|' \
		-e 's|^TSCONFIG=.*|TSCONFIG=$(readlink -f "${BASH_SOURCE[0]}")|' \
		src/utils/tsconfig || die

	# Complete the versioned command names as well.
	echo "complete -F _tsduck \${__ts_cmds[*]/%/-${SLOT}}" \
		>> src/tstools/tsduck-completion.bash || die
	echo "complete -W \"\$__opts\" tsconfig-${SLOT}" \
		>> src/utils/tsconfig-completion.bash || die
}

src_compile() {
	local makeargs
	_tsduck_makeargs makeargs
	emake "${makeargs[@]}"
	if use doc; then
		emake "${makeargs[@]}" docs-html
	fi
}

src_install() {
	local makeargs
	_tsduck_makeargs makeargs
	# SYSROOT prefixes every install path.
	emake "${makeargs[@]}" install SYSROOT="${D}"

	# The files which cannot live under the prefix get versioned names. The
	# other file in etc is for pam_console, which Gentoo does not have.
	rm -r "${ED}${TSDUCK_PREFIX}/etc" || die
	udev_newrules src/libtsduck/config/80-tsduck.rules "80-tsduck-${SLOT}.rules"

	dodoc CHANGELOG.txt LICENSE.txt OTHERS.txt
	if use doc; then
		docinto html
		dodoc "${ED}${TSDUCK_PREFIX}"/share/doc/tsduck/*.html
	fi
	rm -r "${ED}${TSDUCK_PREFIX}/share/doc" || die

	# Every command is available as <name>-<slot>.
	local tool
	for tool in "${ED}${TSDUCK_PREFIX}"/bin/*; do
		tool=${tool##*/}
		dosym -r "${TSDUCK_PREFIX}/bin/${tool}" "/usr/bin/${tool}-${SLOT}"
		dosym "${tool}" "${TSDUCK_PREFIX}/share/bash-completion/completions/${tool}-${SLOT}"
	done

	# So are the pkg-config modules.
	local pc
	insinto /usr/share/pkgconfig
	for pc in tscore tsduck; do
		sed "s/^Requires: tscore/&-${SLOT}/" \
			"${ED}${TSDUCK_PREFIX}/share/pkgconfig/${pc}.pc" \
			> "${T}/${pc}-${SLOT}.pc" || die
		doins "${T}/${pc}-${SLOT}.pc"
	done
}

# Make the plain command names in /usr/bin point at the newest installed slot.
# These links are shared between slots, so Portage cannot own them.
_tsduck_update_links() {
	local bindir="${EROOT}/usr/bin" slots="${EROOT}/usr/lib/tsduck"
	local link target dir slot newest= tool

	# Remove our previous links only: same name as their target, in a slot.
	for link in "${bindir}"/ts*; do
		[[ -L ${link} ]] || continue
		target=$(readlink "${link}")
		if [[ ${target} == ../lib/tsduck/*/bin/"${link##*/}" ]]; then
			rm "${link}" || die
		fi
	done

	for dir in "${slots}"/*/bin; do
		[[ -x ${dir}/tsp ]] || continue
		slot=${dir%/bin}
		slot=${slot##*/}
		if [[ -z ${newest} ]] || ver_test "${slot}" -gt "${newest}"; then
			newest=${slot}
		fi
	done
	[[ -n ${newest} ]] || return 0

	for tool in "${slots}/${newest}"/bin/*; do
		tool=${tool##*/}
		if [[ -e ${bindir}/${tool} || -L ${bindir}/${tool} ]]; then
			ewarn "${bindir}/${tool} belongs to something else, use ${tool}-${newest}"
			continue
		fi
		ln -s "../lib/tsduck/${newest}/bin/${tool}" "${bindir}/${tool}" || die
	done
}

pkg_postinst() {
	udev_reload
	_tsduck_update_links
}

pkg_postrm() {
	udev_reload
	_tsduck_update_links
}
