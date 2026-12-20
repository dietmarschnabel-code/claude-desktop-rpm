Name:           claude-desktop-rpm
Version:        1.0.1
Release:        1%{?dist}
Summary:        Build an RPM of Claude Desktop from Anthropic's official .deb
License:        MIT
URL:            https://github.com/dietmarschnabel-code/claude-desktop-rpm
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch
BuildRequires:  systemd-rpm-macros

# Everything deb2rpm-claude.sh needs at runtime
Requires:       bash
Requires:       alien
Requires:       rpm-build
Requires:       curl
Requires:       gnupg2
Requires:       fakeroot
Requires:       gawk
Requires:       sed
Requires:       grep
Requires:       coreutils
Requires:       findutils

%description
Downloads the latest Claude Desktop .deb from Anthropic's apt repository,
verifies it (signing key, signed Release file, SHA256 hashes) and converts it
to an RPM for Fedora/RHEL with alien. Installs the command "claude-desktop-rpm".

This is an unofficial helper and is not affiliated with Anthropic.

%package service
Summary:        Optional systemd timer that builds (and optionally installs) new Claude Desktop RPMs
Requires:       %{name} = %{version}-%{release}
Requires:       dnf
%{?systemd_requires}

%description service
A systemd service and timer that run claude-desktop-rpm daily, keep the built
RPMs in /var/lib/claude-desktop-rpm/rpm-out and, if AUTO_INSTALL=yes is set in
/etc/sysconfig/claude-desktop-rpm, install new versions with dnf.
The timer is not enabled automatically.

%prep
%autosetup

%build
# nothing to build

%install
install -Dpm 0755 deb2rpm-claude.sh %{buildroot}%{_bindir}/claude-desktop-rpm
install -Dpm 0755 packaging/claude-desktop-rpm-install-latest \
    %{buildroot}%{_bindir}/claude-desktop-rpm-install-latest
install -Dpm 0644 packaging/systemd/claude-desktop-rpm-update.service \
    %{buildroot}%{_unitdir}/claude-desktop-rpm-update.service
install -Dpm 0644 packaging/systemd/claude-desktop-rpm-update.timer \
    %{buildroot}%{_unitdir}/claude-desktop-rpm-update.timer
install -Dpm 0644 packaging/claude-desktop-rpm.sysconfig \
    %{buildroot}%{_sysconfdir}/sysconfig/%{name}

%post service
%systemd_post claude-desktop-rpm-update.timer

%preun service
%systemd_preun claude-desktop-rpm-update.timer

%postun service
%systemd_postun_with_restart claude-desktop-rpm-update.timer

%files
%license LICENSE
%doc README.md CHANGELOG.md
%{_bindir}/claude-desktop-rpm

%files service
%{_bindir}/claude-desktop-rpm-install-latest
%{_unitdir}/claude-desktop-rpm-update.service
%{_unitdir}/claude-desktop-rpm-update.timer
%config(noreplace) %{_sysconfdir}/sysconfig/%{name}

%changelog
* Sat Dec 20 2026 dietmarschnabel-code - 1.0.1-1
- Timer also fires 5 minutes after boot (laptop-friendly)
- Retry downloads and, in the service, retry every 5 minutes on network problems
* Sun Dec 13 2026 dietmarschnabel-code - 1.0.0-1
- Initial package: claude-desktop-rpm command and optional systemd timer subpackage
