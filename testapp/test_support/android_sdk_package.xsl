<?xml version="1.0" encoding="UTF-8"?>
<!--
  Writes the package.xml that sdkmanager leaves in a package's directory after it
  installs it, from the package's entry in the repository index. With it in place,
  `sdkmanager \-\-install` (android-emulator-runner runs it) finds the package installed
  at the newest revision and downloads nothing. Used by android_sdk_swift_tar.zsh;
  the same path, channel, os and arch as android_sdk_archive.xsl pick the same entry.

  The entry is copied less its channelRef and archives, renamed localPackage, with the
  license it refers to. Copied elements keep the namespaces in scope in the index, so
  an xsi:type such as "generic:genericDetailsType" still resolves.
-->
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
    xmlns:ns2="http://schemas.android.com/repository/android/common/02">
  <xsl:param name="path"/>
  <xsl:param name="os" select="'linux'"/>
  <xsl:param name="arch" select="'x64'"/>
  <xsl:param name="channel" select="'channel-0'"/>
  <xsl:output method="xml" encoding="UTF-8" standalone="yes" indent="yes"/>

  <xsl:template match="/">
    <xsl:for-each select="/*/remotePackage[@path = $path]
        [(not(channelRef) and $channel = 'channel-0') or channelRef/@ref = $channel]
        [archives/archive[(not(host-os) or host-os = $os) and (not(host-arch) or host-arch = $arch)]]">
      <xsl:sort select="number(concat('0', revision/major))" data-type="number" order="descending"/>
      <xsl:sort select="number(concat('0', revision/minor))" data-type="number" order="descending"/>
      <xsl:sort select="number(concat('0', revision/micro))" data-type="number" order="descending"/>
      <xsl:if test="position() = 1">
        <xsl:variable name="ref" select="uses-license/@ref"/>
        <ns2:repository>
          <xsl:copy-of select="/*/license[@id = $ref]"/>
          <localPackage path="{@path}" obsolete="false">
            <xsl:copy-of select="*[not(self::channelRef or self::archives)]"/>
          </localPackage>
        </ns2:repository>
      </xsl:if>
    </xsl:for-each>
  </xsl:template>
</xsl:stylesheet>
