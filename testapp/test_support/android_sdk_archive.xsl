<?xml version="1.0" encoding="UTF-8"?>
<!--
  Reads an Android SDK repository index (repository2-3.xml, sys-img2-3.xml) for
  android_sdk_swift_tar.zsh, which installs SDK packages with swift_tar instead of
  letting sdkmanager unzip them (the user, 2026-12-19).

  Parameters: path (a package path such as "emulator"), os (linux, macosx, windows),
  arch (x64, aarch64), channel (channel-0 is stable; a package with no channelRef
  counts as channel-0), mode:
    archive  - "URL SHA1 SIZE REVISION" for the newest matching revision, the one
               `sdkmanager \-\-install PATH \-\-channel=0` would pick
    revision - read an installed package.xml: "major.minor.micro" of its localPackage
  android_sdk_package.xsl writes the package.xml itself.
-->
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
  <xsl:param name="path"/>
  <xsl:param name="os" select="'linux'"/>
  <xsl:param name="arch" select="'x64'"/>
  <xsl:param name="channel" select="'channel-0'"/>
  <xsl:param name="mode" select="'archive'"/>
  <xsl:output method="text" encoding="UTF-8"/>

  <xsl:template name="rev">
    <xsl:param name="r"/>
    <xsl:value-of select="concat(number(concat('0', $r/major)), '.', number(concat('0', $r/minor)), '.', number(concat('0', $r/micro)))"/>
  </xsl:template>

  <xsl:template match="/">
    <xsl:choose>
      <xsl:when test="$mode = 'revision'">
        <xsl:call-template name="rev"><xsl:with-param name="r" select="/*/localPackage/revision"/></xsl:call-template>
        <xsl:text>&#10;</xsl:text>
      </xsl:when>
      <xsl:otherwise>
        <xsl:for-each select="/*/remotePackage[@path = $path]
            [(not(channelRef) and $channel = 'channel-0') or channelRef/@ref = $channel]
            [archives/archive[(not(host-os) or host-os = $os) and (not(host-arch) or host-arch = $arch)]]">
          <xsl:sort select="number(concat('0', revision/major))" data-type="number" order="descending"/>
          <xsl:sort select="number(concat('0', revision/minor))" data-type="number" order="descending"/>
          <xsl:sort select="number(concat('0', revision/micro))" data-type="number" order="descending"/>
          <xsl:if test="position() = 1">
            <xsl:variable name="a" select="archives/archive[(not(host-os) or host-os = $os) and (not(host-arch) or host-arch = $arch)][1]/complete"/>
            <xsl:value-of select="concat($a/url, ' ', $a/checksum[@type = 'sha1'], ' ', $a/size, ' ')"/>
            <xsl:call-template name="rev"><xsl:with-param name="r" select="revision"/></xsl:call-template>
            <xsl:text>&#10;</xsl:text>
          </xsl:if>
        </xsl:for-each>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:template>
</xsl:stylesheet>
