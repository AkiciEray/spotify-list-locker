#requires -version 5.1
<#
    Spotify List Locker - Modern Arayüz (WPF)
    -------------------------------------
    VPN tarzı tek butonlu, Spotify görünümlü masaüstü uygulaması.
    Üstten kayıtlı çalma listesi seçilir, ortadaki butonla koruma açılır/kapanır.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$script:Root = $PSScriptRoot
if (-not $script:Root) { $script:Root = Split-Path -Parent $MyInvocation.MyCommand.Definition }
$script:AppVersion = '0.5'
$script:ConfigPath = Join-Path $script:Root 'config.json'
$script:IsFirstRun = -not (Test-Path -LiteralPath $script:ConfigPath)
$script:EnginePath = Join-Path $script:Root 'SpotifyListLockerEngine.ps1'
$script:StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'SpotifyListLocker.lnk'

# ---------------------------------------------------------------------------
# Tek kopya çalışma
# ---------------------------------------------------------------------------

$script:Mutex = New-Object System.Threading.Mutex($false, 'Local\SpotifyListLocker')
$owned = $false
try {
    $owned = $script:Mutex.WaitOne(0)
} catch [System.Threading.AbandonedMutexException] {
    $owned = $true
}

if (-not $owned) {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(
        "Spotify List Locker is already running.`r`n`r`nSpotify List Locker zaten çalışıyor.",
        'Spotify List Locker',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    )
    exit 0
}

# ---------------------------------------------------------------------------
# Motor ve ayarlar
# ---------------------------------------------------------------------------

. $script:EnginePath
Initialize-Engine -Root $script:Root

$defaultConfig = [pscustomobject]@{
    playlistUri          = ''
    playlistName         = ''
    checkIntervalSeconds = 4
    autoShuffle          = $true
    repeatContext        = $true
    skipAds              = $true
    selectMode           = 'random'
    language             = 'en'
    pinnedPlaylists      = @()
}

$script:Config = $defaultConfig

if (Test-Path -LiteralPath $script:ConfigPath) {
    try {
        $rawConfig = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8
        $userConfig = $rawConfig | ConvertFrom-Json
        foreach ($prop in $userConfig.PSObject.Properties) {
            if ($defaultConfig.PSObject.Properties.Name -contains $prop.Name) {
                $script:Config.($prop.Name) = $prop.Value
            }
        }
    } catch {
        Write-EngineLog "config.json okunamadı, varsayılan ayarlar kullanılıyor: $($_.Exception.Message)" 'WARN'
    }
}

if ($script:Config.playlistUri -cnotmatch '^spotify:playlist:[A-Za-z0-9]{22}$') {
    $script:Config.playlistUri = $defaultConfig.playlistUri
}
$script:Config.playlistName = ([string]$script:Config.playlistName).Trim()
if (-not $script:Config.playlistName) { $script:Config.playlistName = $defaultConfig.playlistName }

try { $script:Config.checkIntervalSeconds = [int]$script:Config.checkIntervalSeconds } catch { $script:Config.checkIntervalSeconds = 4 }
if ($script:Config.checkIntervalSeconds -lt 2) { $script:Config.checkIntervalSeconds = 2 }
if ($script:Config.checkIntervalSeconds -gt 60) { $script:Config.checkIntervalSeconds = 60 }

if ($script:Config.autoShuffle -isnot [bool]) { $script:Config.autoShuffle = $true }
if ($script:Config.repeatContext -isnot [bool]) { $script:Config.repeatContext = $true }
if ($script:Config.skipAds -isnot [bool]) { $script:Config.skipAds = $true }

$script:Config.selectMode = [string]$script:Config.selectMode
if ($script:Config.selectMode -ne 'sequential') { $script:Config.selectMode = 'random' }

$script:Config.language = ([string]$script:Config.language).ToLowerInvariant()
if ($script:Config.language -notin @('tr', 'en')) { $script:Config.language = 'en' }

# Sabitlenen listeler: yalnizca gecerli liste URI'leri, tekrarsiz.
$pins = New-Object System.Collections.ArrayList
foreach ($pinUri in @($script:Config.pinnedPlaylists)) {
    $s = [string]$pinUri
    if ($s -cnotmatch '^spotify:playlist:[A-Za-z0-9]{22}$') { continue }
    $dup = $false
    foreach ($existing in $pins) { if ([string]$existing -ceq $s) { $dup = $true; break } }
    if (-not $dup) { [void]$pins.Add($s) }
}
$script:Config.pinnedPlaylists = @($pins)

# Hedef liste boşsa (örneğin config.example.json kopyalandıysa) ilk çalıştırma
# akışını kullan: kayıtlı ilk liste hedef seçilir ve config.json kaydedilir.
if (-not $script:Config.playlistUri) { $script:IsFirstRun = $true }

# ---------------------------------------------------------------------------
# Arayüz (XAML)
# ---------------------------------------------------------------------------

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# Sarki listesi ogeleri: calan sarki vurgusunun canli guncellenmesi icin
Add-Type -TypeDefinition @'
using System.ComponentModel;

public class TrackItem : INotifyPropertyChanged
{
    public string Name { get; set; }
    public string Artist { get; set; }
    public string Uri { get; set; }

    private string _badge = "";
    public string Badge
    {
        get { return _badge; }
        set
        {
            if (_badge != value)
            {
                _badge = value;
                OnPropertyChanged("Badge");
            }
        }
    }

    private bool _isPlaying;
    public bool IsPlaying
    {
        get { return _isPlaying; }
        set
        {
            if (_isPlaying != value)
            {
                _isPlaying = value;
                OnPropertyChanged("IsPlaying");
            }
        }
    }

    public event PropertyChangedEventHandler PropertyChanged;

    private void OnPropertyChanged(string name)
    {
        PropertyChangedEventHandler handler = PropertyChanged;
        if (handler != null) { handler(this, new PropertyChangedEventArgs(name)); }
    }
}
'@

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        x:Name="MainWindow" Title="Spotify List Locker" Width="920" Height="820"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI Variable Display, Segoe UI"
        TextOptions.TextFormattingMode="Display" SnapsToDevicePixels="True" UseLayoutRounding="True">
  <Window.Resources>

    <Style x:Key="WindowBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#A0A0AA"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Width" Value="34"/>
      <Setter Property="Height" Value="30"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bg" CornerRadius="8" Background="{TemplateBinding Background}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bg" Property="Background" Value="#22222A"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="PinBtn" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="26"/>
      <Setter Property="Height" Value="26"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="pbg" CornerRadius="6" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="pbg" Property="Background" Value="#22222A"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="pbg" Property="Opacity" Value="0.7"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="PillToggle" TargetType="ToggleButton">
      <Setter Property="Foreground" Value="#C9C9D1"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToggleButton">
            <Border x:Name="b" CornerRadius="15" Background="#16161B" BorderBrush="#282830" BorderThickness="1" Padding="14,7">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#3D3D48"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="b" Property="Opacity" Value="0.75"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="#123A20"/>
                <Setter TargetName="b" Property="BorderBrush" Value="#1DB954"/>
                <Setter Property="Foreground" Value="#EAFBEF"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="SlimScroll" TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageUpCommand" Focusable="False">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command="ScrollBar.PageDownCommand" Focusable="False">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Background="#3A3A44"/></ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="FlatItem" TargetType="ListBoxItem">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <ContentPresenter/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Setter Property="Margin" Value="0,1"/>
      <Setter Property="Padding" Value="0"/>
      <Setter Property="AutomationProperties.Name" Value="{Binding Name}"/>
      <Setter Property="Focusable" Value="False"/>
    </Style>

  </Window.Resources>

  <Border x:Name="RootBorder" CornerRadius="20" Background="#0D0D10" BorderBrush="#26262E" BorderThickness="1">
    <Border.Effect>
      <DropShadowEffect Color="#000000" BlurRadius="24" ShadowDepth="0" Opacity="0.65"/>
    </Border.Effect>
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="48"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>

      <!-- Baslik cubugu -->
      <Grid x:Name="TitleBar" Grid.Row="0" Background="Transparent">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="18,0,0,0">
          <Ellipse Width="10" Height="10" Fill="#1DB954"/>
          <TextBlock Text="Spotify List Locker" Foreground="#F5F5F7" FontSize="13" FontWeight="SemiBold" Margin="10,0,0,0" VerticalAlignment="Center"/>
          <TextBlock x:Name="TitleSub" Text="Spotify liste kilidi" Foreground="#63636D" FontSize="11" Margin="10,1,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" Margin="0,0,10,0" VerticalAlignment="Center">
          <Button x:Name="SettingsBtn" Style="{StaticResource WindowBtn}" Content="&#xE713;" ToolTip="Ayarlar"
                  AutomationProperties.AutomationId="SettingsBtn"/>
          <Button x:Name="MinBtn" Style="{StaticResource WindowBtn}" Content="&#xE921;" ToolTip="Küçült"
                  AutomationProperties.AutomationId="MinBtn"/>
          <Button x:Name="CloseBtn" Style="{StaticResource WindowBtn}" Content="&#xE8BB;" ToolTip="Kapat (korumayı durdurur)"
                  AutomationProperties.AutomationId="CloseBtn"/>
        </StackPanel>
      </Grid>

      <!-- Icerik -->
      <Grid Grid.Row="1" Margin="18,2,18,14">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="380"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>

        <!-- Arama -->
        <Grid Grid.Row="0" Grid.Column="0" Margin="0,0,10,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Border CornerRadius="12" Background="#17171C" BorderBrush="#26262E" BorderThickness="1">
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="14" Foreground="#7A7A85" Margin="14,0,0,0" VerticalAlignment="Center"/>
              <TextBox x:Name="SearchBox" Grid.Column="1" Background="Transparent" BorderThickness="0"
                       Foreground="#F0F0F2" CaretBrush="#1DB954" FontSize="13" Padding="10,11,12,11"
                       VerticalContentAlignment="Center" AutomationProperties.AutomationId="SearchBox"/>
              <TextBlock x:Name="SearchHint" Grid.Column="1" Text="Liste ara..." Foreground="#66667A"
                         Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
            </Grid>
          </Border>
          <Button x:Name="RefreshBtn" Grid.Column="1" Style="{StaticResource WindowBtn}" Width="42" Height="42"
                  FontSize="13" Content="&#xE72C;" Margin="8,0,0,0" ToolTip="Listeleri ve şarkıları yenile"
                  AutomationProperties.AutomationId="RefreshBtn"/>
        </Grid>

        <!-- Sarki paneli basligi ve secim modu -->
        <Grid Grid.Row="0" Grid.Column="1" Margin="10,0,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel VerticalAlignment="Center">
            <TextBlock x:Name="TracksHeader" Text="Şu an açık liste" Foreground="#F0F0F3" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="TracksSub" Text="Soldan liste seçin" Foreground="#787882" FontSize="10.5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="ModeLabel" Text="Seçim:" Foreground="#8E8E99" FontSize="11" VerticalAlignment="Center" Margin="0,0,7,0"/>
            <ToggleButton x:Name="ModeRandomChk" Style="{StaticResource PillToggle}" Content="Rastgele" FontSize="11.5" Margin="0,0,7,0"
                          ToolTip="Düzeltmede listeden rastgele bir şarkı seçilir"
                          AutomationProperties.AutomationId="ModeRandomChk"/>
            <ToggleButton x:Name="ModeSeqChk" Style="{StaticResource PillToggle}" Content="Sıralı" FontSize="11.5"
                          ToolTip="Düzeltmede liste sırayla çalar (shuffle kapatılır)"
                          AutomationProperties.AutomationId="ModeSeqChk"/>
          </StackPanel>
        </Grid>

        <!-- Kayitli listeler -->
        <Border Grid.Row="1" Grid.Column="0" CornerRadius="14" Background="#101014" BorderBrush="#22222A" BorderThickness="1" Margin="0,12,10,4">
          <Grid>
            <ListBox x:Name="PlaylistList" Background="Transparent" BorderThickness="0" Margin="6" Padding="0,4"
                     SelectionMode="Single" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                     ScrollViewer.VerticalScrollBarVisibility="Auto"
                     ItemContainerStyle="{StaticResource FlatItem}"
                     AutomationProperties.AutomationId="PlaylistList">
              <ListBox.Resources>
                <Style TargetType="ScrollBar" BasedOn="{StaticResource SlimScroll}"/>
              </ListBox.Resources>
              <ListBox.ItemTemplate>
                <DataTemplate>
                  <Border x:Name="card" CornerRadius="10" Padding="10,9" Background="Transparent">
                    <Grid>
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                      </Grid.ColumnDefinitions>
                      <Border Width="34" Height="34" CornerRadius="9" Background="#1B1B21">
                        <TextBlock Text="&#xE768;" FontFamily="Segoe MDL2 Assets" FontSize="13" Foreground="#1DB954"
                                   HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Border>
                      <StackPanel Grid.Column="1" Margin="11,0,6,0" VerticalAlignment="Center">
                        <TextBlock Text="{Binding Name}" Foreground="#F0F0F3" FontSize="13.5" TextTrimming="CharacterEllipsis"/>
                        <TextBlock Text="{Binding Info}" Foreground="#787882" FontSize="10.5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                      </StackPanel>
                      <Button x:Name="pinbtn" Grid.Column="2" Tag="pin" Style="{StaticResource PinBtn}"
                              ToolTip="{Binding PinTip}" AutomationProperties.AutomationId="PinBtn">
                        <TextBlock x:Name="pinglyph" FontFamily="Segoe MDL2 Assets" FontSize="12">
                          <TextBlock.Style>
                            <Style TargetType="TextBlock">
                              <Setter Property="Text" Value="&#xE718;"/>
                              <Setter Property="Foreground" Value="#5C5C66"/>
                              <Style.Triggers>
                                <DataTrigger Binding="{Binding Pinned}" Value="True">
                                  <Setter Property="Text" Value="&#xE840;"/>
                                  <Setter Property="Foreground" Value="#1ED760"/>
                                </DataTrigger>
                              </Style.Triggers>
                            </Style>
                          </TextBlock.Style>
                        </TextBlock>
                      </Button>
                      <TextBlock x:Name="check" Grid.Column="3" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="15"
                                 Foreground="#1ED760" VerticalAlignment="Center" Visibility="Collapsed"/>
                    </Grid>
                  </Border>
                  <DataTemplate.Triggers>
                    <DataTrigger Binding="{Binding IsMouseOver, RelativeSource={RelativeSource AncestorType=ListBoxItem}}" Value="True">
                      <Setter TargetName="card" Property="Background" Value="#1A1A20"/>
                    </DataTrigger>
                    <DataTrigger Binding="{Binding IsSelected, RelativeSource={RelativeSource AncestorType=ListBoxItem}}" Value="True">
                      <Setter TargetName="card" Property="Background" Value="#12301C"/>
                      <Setter TargetName="check" Property="Visibility" Value="Visible"/>
                    </DataTrigger>
                  </DataTemplate.Triggers>
                </DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
            <TextBlock x:Name="ListEmptyText" Text="Listeler yükleniyor..." Foreground="#6E6E78" FontSize="12"
                       HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center"
                       TextWrapping="Wrap" MaxWidth="260" Visibility="Collapsed"/>
          </Grid>
        </Border>

        <!-- Aktif listedeki sarkilar -->
        <Border Grid.Row="1" Grid.Column="1" CornerRadius="14" Background="#101014" BorderBrush="#22222A" BorderThickness="1" Margin="10,12,0,4">
          <Grid>
            <ListBox x:Name="TrackList" Background="Transparent" BorderThickness="0" Margin="6" Padding="0,4"
                     SelectionMode="Single" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                     ScrollViewer.VerticalScrollBarVisibility="Auto"
                     ItemContainerStyle="{StaticResource FlatItem}"
                     AutomationProperties.AutomationId="TrackList">
              <ListBox.Resources>
                <Style TargetType="ScrollBar" BasedOn="{StaticResource SlimScroll}"/>
              </ListBox.Resources>
              <ListBox.ItemTemplate>
                <DataTemplate>
                  <Border x:Name="tcard" CornerRadius="10" Padding="10,7" Background="Transparent">
                    <Grid>
                      <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                      </Grid.ColumnDefinitions>
                      <TextBlock x:Name="tplay" Text="&#xE768;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="#1ED760"
                                 Width="18" VerticalAlignment="Center" Visibility="Collapsed"/>
                      <StackPanel Grid.Column="1" Margin="4,0,8,0" VerticalAlignment="Center">
                        <TextBlock x:Name="tname" Text="{Binding Name}" Foreground="#F0F0F3" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
                        <TextBlock x:Name="tartist" Text="{Binding Artist}" Foreground="#787882" FontSize="10.5" Margin="0,1,0,0" TextTrimming="CharacterEllipsis"/>
                      </StackPanel>
                      <TextBlock x:Name="tbadge" Grid.Column="2" Text="{Binding Badge}" Foreground="#1ED760" FontSize="10.5"
                                 VerticalAlignment="Center" Visibility="Collapsed"/>
                    </Grid>
                  </Border>
                  <DataTemplate.Triggers>
                    <DataTrigger Binding="{Binding IsMouseOver, RelativeSource={RelativeSource AncestorType=ListBoxItem}}" Value="True">
                      <Setter TargetName="tcard" Property="Background" Value="#1A1A20"/>
                    </DataTrigger>
                    <DataTrigger Binding="{Binding IsPlaying}" Value="True">
                      <Setter TargetName="tcard" Property="Background" Value="#12301C"/>
                      <Setter TargetName="tplay" Property="Visibility" Value="Visible"/>
                      <Setter TargetName="tbadge" Property="Visibility" Value="Visible"/>
                      <Setter TargetName="tname" Property="Foreground" Value="#A9F5C1"/>
                    </DataTrigger>
                  </DataTemplate.Triggers>
                </DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
            <TextBlock x:Name="TracksEmptyText" Text="Soldan bir çalma listesi seçin." Foreground="#6E6E78" FontSize="12"
                       HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center"
                       TextWrapping="Wrap" MaxWidth="300"/>
          </Grid>
        </Border>

        <!-- Buyuk buton -->
        <StackPanel Grid.Row="2" Grid.ColumnSpan="2" HorizontalAlignment="Center" Margin="0,12,0,0">
          <Button x:Name="ToggleBtn" Width="176" Height="176" Cursor="Hand" Background="Transparent"
                  BorderThickness="0" Focusable="False" AutomationProperties.AutomationId="ToggleBtn">
            <Button.Template>
              <ControlTemplate TargetType="Button">
                <Grid>
                  <Ellipse x:Name="Ring" Width="176" Height="176" Stroke="#2B2B34" StrokeThickness="2.5" Fill="#131318"/>
                  <Ellipse x:Name="Inner" Width="148" Height="148" Fill="#1A1A20"/>
                  <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Grid>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsMouseOver" Value="True">
                    <Setter TargetName="Ring" Property="Stroke" Value="#2FA95C"/>
                  </Trigger>
                  <Trigger Property="CommandParameter" Value="on">
                    <Setter TargetName="Ring" Property="Stroke" Value="#1ED760"/>
                    <Setter TargetName="Ring" Property="Fill" Value="#123A20"/>
                    <Setter TargetName="Inner" Property="Fill" Value="#1DB954"/>
                    <Setter TargetName="Inner" Property="Effect">
                      <Setter.Value>
                        <DropShadowEffect Color="#1DB954" BlurRadius="55" ShadowDepth="0" Opacity="0.85"/>
                      </Setter.Value>
                    </Setter>
                  </Trigger>
                  <Trigger Property="CommandParameter" Value="busy">
                    <Setter TargetName="Ring" Property="Stroke" Value="#C9A227"/>
                  </Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate>
            </Button.Template>
            <StackPanel>
              <TextBlock x:Name="Glyph" Text="&#xE7E8;" FontFamily="Segoe MDL2 Assets" FontSize="44"
                         Foreground="#6E6E78" HorizontalAlignment="Center"/>
              <TextBlock x:Name="BtnText" Text="BAŞLAT" FontSize="12.5" FontWeight="SemiBold" Foreground="#9A9AA3"
                         HorizontalAlignment="Center" Margin="0,6,0,0"/>
            </StackPanel>
          </Button>
          <TextBlock x:Name="StatusTitle" Text="Liste seçin" FontSize="19" FontWeight="SemiBold" Foreground="#FFFFFF"
                     HorizontalAlignment="Center" Margin="0,16,0,0"/>
          <TextBlock x:Name="StatusSub" Text="Üstten bir çalma listesi seçin" FontSize="12" Foreground="#8E8E99"
                     HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" MaxWidth="340" Margin="0,6,0,0"/>
          <TextBlock x:Name="StatusStats" Text="" FontSize="11" Foreground="#5FBF7E"
                     HorizontalAlignment="Center" Margin="0,4,0,0"/>
        </StackPanel>

        <!-- Secenekler -->
        <StackPanel Grid.Row="3" Grid.ColumnSpan="2" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,14,0,0">
          <ToggleButton x:Name="ShuffleChk" Style="{StaticResource PillToggle}" Content="Karıştır" Margin="0,0,8,0"
                        ToolTip="Düzeltmeden sonra karıştırmayı açar" AutomationProperties.AutomationId="ShuffleChk"/>
          <ToggleButton x:Name="RepeatChk" Style="{StaticResource PillToggle}" Content="Tekrar" Margin="0,0,8,0"
                        ToolTip="Düzeltmeden sonra liste tekrarını açar" AutomationProperties.AutomationId="RepeatChk"/>
          <ToggleButton x:Name="AdsChk" Style="{StaticResource PillToggle}" Content="Reklamda bekle"
                        ToolTip="Reklam çalarken listeye müdahale etmez" AutomationProperties.AutomationId="AdsChk"/>
        </StackPanel>

        <!-- Alt satir -->
        <Grid Grid.Row="4" Grid.ColumnSpan="2" Margin="0,14,0,0">
          <TextBlock x:Name="FooterText" Text="Spotify Free uyumlu · Premium gerekmez" Foreground="#5C5C66" FontSize="10.5" VerticalAlignment="Center"/>
          <ToggleButton x:Name="AutostartChk" Style="{StaticResource PillToggle}" Content="PC açılışında başlat"
                        HorizontalAlignment="Right" FontSize="11" Padding="12,6"
                        ToolTip="Windows açıldığında uygulamayı otomatik başlatır"
                        AutomationProperties.AutomationId="AutostartChk"/>
        </Grid>
      </Grid>

      <!-- Ayarlar paneli -->
      <Grid x:Name="SettingsOverlay" Grid.Row="0" Grid.RowSpan="2" Visibility="Collapsed">
        <Border x:Name="SettingsBackdrop" CornerRadius="20" Background="#C8000000"/>
        <Border x:Name="SettingsCard" Width="396" CornerRadius="16" Background="#15151A" BorderBrush="#2C2C35" BorderThickness="1"
                HorizontalAlignment="Center" VerticalAlignment="Center" Padding="24,18,24,22">
          <Border.Effect>
            <DropShadowEffect Color="#000000" BlurRadius="30" ShadowDepth="0" Opacity="0.7"/>
          </Border.Effect>
          <StackPanel>
            <Grid>
              <TextBlock x:Name="SettingsTitle" Text="Ayarlar" Foreground="#F5F5F7" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
              <Button x:Name="SettingsCloseBtn" Style="{StaticResource WindowBtn}" Content="&#xE8BB;" HorizontalAlignment="Right"
                      ToolTip="Kapat" AutomationProperties.AutomationId="SettingsCloseBtn"/>
            </Grid>
            <Border Height="1" Background="#24242C" Margin="0,12,0,16"/>
            <TextBlock x:Name="LangLabel" Text="Dil" Foreground="#8E8E99" FontSize="11" FontWeight="SemiBold"/>
            <StackPanel Orientation="Horizontal" Margin="0,10,0,0">
              <ToggleButton x:Name="LangTrChk" Style="{StaticResource PillToggle}" Content="Türkçe" Margin="0,0,8,0"
                            ToolTip="Arayüzü Türkçe kullan" AutomationProperties.AutomationId="LangTrChk"/>
              <ToggleButton x:Name="LangEnChk" Style="{StaticResource PillToggle}" Content="English"
                            ToolTip="Use the interface in English" AutomationProperties.AutomationId="LangEnChk"/>
            </StackPanel>
            <TextBlock x:Name="LangNote" Text="Arayüz dili anında değişir." Foreground="#6E6E78" FontSize="10.5" Margin="0,10,0,0" TextWrapping="Wrap"/>
            <TextBlock x:Name="SettingsNote" Text="Şarkı listesindeki bir şarkıya tıklayarak çalan şarkıyı değiştirebilirsin."
                       Foreground="#6E6E78" FontSize="10.5" Margin="0,14,0,0" TextWrapping="Wrap"/>
            <TextBlock x:Name="SettingsVersion" Text="Spotify List Locker v0.5 · Windows 10/11 · MIT Lisansı"
                       Foreground="#4E4E58" FontSize="10" Margin="0,16,0,0"/>
          </StackPanel>
        </Border>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

try {
    $window = [Windows.Markup.XamlReader]::Parse($xaml)
} catch {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(
        "Arayüz yüklenemedi:`n`n$($_.Exception.Message)",
        'Spotify List Locker',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    )
    try { $script:Mutex.ReleaseMutex(); $script:Mutex.Dispose() } catch {}
    exit 1
}

$script:TitleBar     = $window.FindName('TitleBar')
$script:MinBtn       = $window.FindName('MinBtn')
$script:CloseBtn     = $window.FindName('CloseBtn')
$script:SearchBox    = $window.FindName('SearchBox')
$script:SearchHint   = $window.FindName('SearchHint')
$script:RefreshBtn   = $window.FindName('RefreshBtn')
$script:PlaylistList = $window.FindName('PlaylistList')
$script:ListEmptyText= $window.FindName('ListEmptyText')
$script:ToggleBtn    = $window.FindName('ToggleBtn')
$script:Glyph        = $window.FindName('Glyph')
$script:BtnText      = $window.FindName('BtnText')
$script:StatusTitle  = $window.FindName('StatusTitle')
$script:StatusSub    = $window.FindName('StatusSub')
$script:StatusStats  = $window.FindName('StatusStats')
$script:ShuffleChk   = $window.FindName('ShuffleChk')
$script:RepeatChk    = $window.FindName('RepeatChk')
$script:AdsChk       = $window.FindName('AdsChk')
$script:AutostartChk = $window.FindName('AutostartChk')
$script:TracksHeader = $window.FindName('TracksHeader')
$script:TracksSub    = $window.FindName('TracksSub')
$script:TrackList    = $window.FindName('TrackList')
$script:TracksEmptyText = $window.FindName('TracksEmptyText')
$script:ModeRandomChk = $window.FindName('ModeRandomChk')
$script:ModeSeqChk    = $window.FindName('ModeSeqChk')
$script:TitleSub     = $window.FindName('TitleSub')
$script:ModeLabel    = $window.FindName('ModeLabel')
$script:FooterText   = $window.FindName('FooterText')
$script:SettingsBtn  = $window.FindName('SettingsBtn')
$script:SettingsOverlay = $window.FindName('SettingsOverlay')
$script:SettingsBackdrop = $window.FindName('SettingsBackdrop')
$script:SettingsTitle = $window.FindName('SettingsTitle')
$script:SettingsCloseBtn = $window.FindName('SettingsCloseBtn')
$script:LangLabel    = $window.FindName('LangLabel')
$script:LangTrChk    = $window.FindName('LangTrChk')
$script:LangEnChk    = $window.FindName('LangEnChk')
$script:LangNote     = $window.FindName('LangNote')
$script:SettingsNote = $window.FindName('SettingsNote')
$script:SettingsVersion = $window.FindName('SettingsVersion')

# Pencere simgesi
try {
    $iconPath = Join-Path $script:Root 'spotify.ico'
    if (Test-Path -LiteralPath $iconPath) {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.UriSource = New-Object System.Uri($iconPath)
        $bmp.EndInit()
        $window.Icon = $bmp
    }
} catch {}

# ---------------------------------------------------------------------------
# Durum değişkenleri
# ---------------------------------------------------------------------------

$script:Loading = $true
$script:AllPlaylists = @()
$script:SelectedUri = $script:Config.playlistUri
$script:SelectedName = $script:Config.playlistName
$script:HintUntil = [DateTime]::MinValue
$script:BtnMode = ''
$script:Refreshing = $false
$script:ListState = 'idle'
$script:ListErrorMessage = ''
$script:TrackItems = @()
$script:LastHighlightUri = ''
$script:TracksLoading = $false
$script:TracksState = 'idle'   # idle | loading | error | ok
$script:TracksCount = 0
$script:BtnLabelKey = ''
$script:PendingTrackUri = ''
$script:PendingTrackName = ''
$script:PendingTrackRetryAt = [DateTime]::MinValue
$script:PendingTrackTries = 0
$script:WorkerState = $null
$script:WorkerPS = $null
$script:WorkerRS = $null
$script:WorkerHandle = $null

# ---------------------------------------------------------------------------
# Dil (TR/EN)
# ---------------------------------------------------------------------------

$script:Lang = 'en'

$script:Strings = @{
    tr = @{
        windowSub        = 'Spotify liste kilidi'
        tipSettings      = 'Ayarlar'
        tipMin           = 'Küçült'
        tipClose         = 'Kapat (korumayı durdurur)'
        searchHint       = 'Liste ara...'
        tipRefresh       = 'Listeleri ve şarkıları yenile'
        modeLabel        = 'Seçim:'
        modeRandom       = 'Rastgele'
        modeSeq          = 'Sıralı'
        tipModeRandom    = 'Düzeltmede listeden rastgele bir şarkı seçilir'
        tipModeSeq       = 'Düzeltmede liste sırayla çalar (shuffle kapatılır)'
        optShuffle       = 'Karıştır'
        tipShuffle       = 'Düzeltmeden sonra karıştırmayı açar'
        optRepeat        = 'Tekrar'
        tipRepeat        = 'Düzeltmeden sonra liste tekrarını açar'
        optAds           = 'Reklamda bekle'
        tipAds           = 'Reklam çalarken listeye müdahale etmez'
        optAutostart     = 'PC açılışında başlat'
        tipAutostart     = 'Windows açıldığında uygulamayı otomatik başlatır'
        footer           = 'Spotify Free uyumlu · Premium gerekmez'
        tracksHeader     = 'Şu an açık liste'
        tracksSubPick    = 'Soldan liste seçin'
        tracksLoading    = 'Şarkılar yükleniyor...'
        tracksCount      = '{0} şarkı · şarkıya tıklayınca çalar'
        tracksUnavailable = 'Spotify kapalı olabilir'
        tracksNoItems    = 'Bu listede şarkı bulunamadı.'
        tracksError      = "Şarkı listesi alınamadı.`nSpotify açık mı? 'Yenile' (↻) düğmesini deneyin."
        tracksEmptyPick  = 'Soldan bir çalma listesi seçin.'
        loadingLists     = 'Listeler yükleniyor...'
        noMatch          = 'Aramaya uyan liste yok'
        noPlaylists      = 'Kayıtlı çalma listesi bulunamadı'
        playlistsError   = "Spotify'a ulaşılamadı.`nSpotify'ı açıp 'Yenile'ye basın."
        playlistInfo     = 'Spotify çalma listesi'
        btnStart         = 'BAŞLAT'
        btnStop          = 'DURDUR'
        btnStopping      = 'DURDURULUYOR'
        btnStarting      = 'BAŞLATILIYOR'
        guardActive      = 'Koruma Aktif'
        guardOff         = 'Koruma Kapalı'
        pickList         = 'Liste seçin'
        pickAbove        = 'Üstten bir çalma listesi seçin'
        targetStart      = 'Hedef: {0} · Başlatmak için ortadaki butona bas'
        stopping         = 'Durduruluyor...'
        stoppingSub      = 'Arka plan kontrolü kapatılıyor'
        starting         = 'Başlatılıyor...'
        spotifyClosed    = 'Spotify kapalı'
        spotifyClosedSub = "Spotify uygulamasını açın, sonra Yenile'ye basın."
        switchingTo      = 'Yeni hedefe geçiliyor: {0}'
        playingNow       = 'Çalıyor: {0}'
        listGuarded      = 'Liste korunuyor'
        adPlaying        = 'Reklam çalıyor (bekleniyor)'
        musicPaused      = 'Müzik duraklatıldı · müdahale edilmiyor'
        outOfList        = 'Liste dışı algılandı, düzeltiliyor...'
        returning        = 'Listeye dönülüyor...'
        noPlaylist       = 'Liste seçilmedi'
        targetPending    = 'Hedef güncellendi (beklemede)'
        verifyFailed     = 'Düzeltme doğrulanamadı'
        cooldown         = 'Kısa mola (çok sık düzeltme)'
        cliMissing       = 'Spotify CLI bulunamadı'
        nothingPlaying   = 'Çalan bir şey yok'
        unknownContext   = 'Bağlam bilinmiyor'
        noLocalDevice    = 'Yerel cihaz bulunamadı'
        otherDevice      = 'Başka cihazda çalıyor'
        deviceInfoError  = 'Cihaz bilgisi alınamadı'
        workerError      = 'Hata (guard.log dosyasına bakın)'
        statsMode        = 'Mod: {0}'
        statsFixes       = 'Düzeltme: {0}'
        statsLast        = 'son {0}'
        hintPickFirst    = 'Önce üstten bir çalma listesi seçin.'
        hintModeRandom   = 'Seçim modu: Rastgele'
        hintModeSeq      = 'Seçim modu: Sıralı'
        badge            = 'çalıyor'
        settingsTitle    = 'Ayarlar'
        langLabel        = 'Dil'
        tipLangTr        = 'Arayüzü Türkçe kullan'
        tipLangEn        = 'Use the interface in English'
        tipSettingsClose = 'Ayarları kapat'
        langNote         = 'Arayüz dili anında değişir.'
        settingsNote     = 'Şarkı listesindeki bir şarkıya tıklayarak çalan şarkıyı değiştirebilirsin.'
        settingsVersion  = 'Spotify List Locker v{0} · Windows 10/11 · MIT Lisansı'
        pinAdd           = 'Listeyi sabitle'
        pinRemove        = 'Sabitlemeyi kaldır'
        trackHintPlaying = 'Bu şarkı zaten çalıyor: {0}'
        trackHintResumed = 'Devam ediliyor: {0}'
        trackHintSwitching = 'Şarkıya geçiliyor: {0}'
        trackHintQueued  = 'Reklam sürüyor; şarkı reklam bitince çalacak: {0}'
        trackHintFallback = 'Şarkı kuyruğa alındı: {0}'
        trackHintFailed  = 'Şarkı değiştirilemedi: {0}'
    }
    en = @{
        windowSub        = 'Spotify playlist lock'
        tipSettings      = 'Settings'
        tipMin           = 'Minimize'
        tipClose         = 'Close (stops the guard)'
        searchHint       = 'Search playlists...'
        tipRefresh       = 'Refresh playlists and tracks'
        modeLabel        = 'Mode:'
        modeRandom       = 'Random'
        modeSeq          = 'Sequential'
        tipModeRandom    = 'A random track is picked from the playlist on each fix'
        tipModeSeq       = 'Playlist plays in order on fixes (shuffle off)'
        optShuffle       = 'Shuffle'
        tipShuffle       = 'Enables shuffle after a fix'
        optRepeat        = 'Repeat'
        tipRepeat        = 'Enables playlist repeat after a fix'
        optAds           = 'Wait during ads'
        tipAds           = "Doesn't interfere while an ad is playing"
        optAutostart     = 'Start with Windows'
        tipAutostart     = 'Launches the app automatically when Windows starts'
        footer           = 'Works with Spotify Free · no Premium needed'
        tracksHeader     = 'Current playlist'
        tracksSubPick    = 'Pick a playlist on the left'
        tracksLoading    = 'Loading tracks...'
        tracksCount      = '{0} tracks · click a track to play it'
        tracksUnavailable = 'Spotify may be closed'
        tracksNoItems    = 'No tracks found in this playlist.'
        tracksError      = "Couldn't load the track list.`nIs Spotify open? Try the 'Refresh' (↻) button."
        tracksEmptyPick  = 'Select a playlist on the left.'
        loadingLists     = 'Loading playlists...'
        noMatch          = 'No playlists match your search'
        noPlaylists      = 'No saved playlists found'
        playlistsError   = "Couldn't reach Spotify.`nOpen Spotify and press 'Refresh'."
        playlistInfo     = 'Spotify playlist'
        btnStart         = 'START'
        btnStop          = 'STOP'
        btnStopping      = 'STOPPING'
        btnStarting      = 'STARTING'
        guardActive      = 'Guard Active'
        guardOff         = 'Guard Off'
        pickList         = 'Pick a playlist'
        pickAbove        = 'Pick a playlist above'
        targetStart      = 'Target: {0} · press the center button to start'
        stopping         = 'Stopping...'
        stoppingSub      = 'Shutting down the background check'
        starting         = 'Starting...'
        spotifyClosed    = 'Spotify is closed'
        spotifyClosedSub = "Open the Spotify app, then press 'Refresh'."
        switchingTo      = 'Switching to new target: {0}'
        playingNow       = 'Now playing: {0}'
        listGuarded      = 'Playlist guarded'
        adPlaying        = 'Ad playing (waiting)'
        musicPaused      = 'Music paused · not interfering'
        outOfList        = 'Off playlist detected, fixing...'
        returning        = 'Returning to the playlist...'
        noPlaylist       = 'No playlist selected'
        targetPending    = 'Target updated (waiting)'
        verifyFailed     = 'Could not verify the fix'
        cooldown         = 'Short break (too many fixes)'
        cliMissing       = 'Spotify CLI not found'
        nothingPlaying   = 'Nothing is playing'
        unknownContext   = 'Unknown playback context'
        noLocalDevice    = 'Local Spotify device not found'
        otherDevice      = 'Playing on another device'
        deviceInfoError  = "Couldn't get device info"
        workerError      = 'Error (see guard.log)'
        statsMode        = 'Mode: {0}'
        statsFixes       = 'Fixes: {0}'
        statsLast        = 'last {0}'
        hintPickFirst    = 'Select a playlist above first.'
        hintModeRandom   = 'Selection mode: Random'
        hintModeSeq      = 'Selection mode: Sequential'
        badge            = 'playing'
        settingsTitle    = 'Settings'
        langLabel        = 'Language'
        tipLangTr        = 'Use the interface in Turkish'
        tipLangEn        = 'Use the interface in English'
        tipSettingsClose = 'Close settings'
        langNote         = 'The interface language changes instantly.'
        settingsNote     = 'Click a track in the track list to switch the song that is playing.'
        settingsVersion  = 'Spotify List Locker v{0} · Windows 10/11 · MIT License'
        pinAdd           = 'Pin playlist'
        pinRemove        = 'Unpin playlist'
        trackHintPlaying = 'This track is already playing: {0}'
        trackHintResumed = 'Resumed: {0}'
        trackHintSwitching = 'Switching to: {0}'
        trackHintQueued  = "An ad is playing; the track will play when it ends: {0}"
        trackHintFallback = 'Track queued: {0}'
        trackHintFailed  = "Couldn't switch the track: {0}"
    }
}

function T {
    param([string]$Key)

    $table = $script:Strings[$script:Lang]
    if ($table -and $table.ContainsKey($Key)) { return [string]$table[$Key] }
    if ($script:Strings['tr'].ContainsKey($Key)) { return [string]$script:Strings['tr'][$Key] }
    return $Key
}

# Eski GuardEngine sürümlerinden gelen Türkçe durum metinlerini İngilizce
# arayüzde de doğru göstermek için geriye dönük eşleme.
$script:StatusKeyMap = @{
    'Başlatılıyor...'                  = 'starting'
    'Liste seçilmedi'                 = 'noPlaylist'
    'Korunuyor'                       = 'listGuarded'
    'Hedef güncellendi (beklemede)'   = 'targetPending'
    'Yeni listeye geçiliyor...'       = 'switchingTo'
    'Hata (guard.log dosyasına bakın)' = 'workerError'
    'Durduruldu'                      = 'stopped'
    'Kısa mola (çok sık düzeltme)'    = 'cooldown'
    'Spotify CLI bulunamadı'          = 'cliMissing'
    'Spotify kapalı'                  = 'spotifyClosed'
    'Çalan bir şey yok'               = 'nothingPlaying'
    'Reklam çalıyor (bekleniyor)'     = 'adPlaying'
    'Müzik duraklatıldı'              = 'musicPaused'
    'Bağlam bilinmiyor'               = 'unknownContext'
    'Liste dışına çıkıldı'            = 'outOfList'
    'Liste başlatılıyor'              = 'returning'
    'Doğrulanamadı'                   = 'verifyFailed'
    'Yerel cihaz bulunamadı'          = 'noLocalDevice'
    'Başka cihazda çalıyor'           = 'otherDevice'
    'Cihaz bilgisi alınamadı'         = 'deviceInfoError'
}

function Get-WorkerStatusKey {
    param($State)

    if (-not $State) { return '' }
    $key = [string]$State.StatusKey
    if ($key) { return $key }

    $status = [string]$State.Status
    if ($script:StatusKeyMap.ContainsKey($status)) { return [string]$script:StatusKeyMap[$status] }
    return ''
}

function Get-WorkerStatusText {
    param($State)

    $key = Get-WorkerStatusKey -State $State
    switch ($key) {
        'starting'        { return T 'starting' }
        'noPlaylist'      { return T 'noPlaylist' }
        'listGuarded'     { if ($State.TrackInfo) { return ((T 'playingNow') -f $State.TrackInfo) } return T 'listGuarded' }
        'adPlaying'       { if ($State.TrackInfo) { return (T 'adPlaying') + " · $($State.TrackInfo)" } return T 'adPlaying' }
        'musicPaused'     { return T 'musicPaused' }
        'outOfList'       { return T 'outOfList' }
        'returning'       { return T 'returning' }
        'switchingTo'     { return ((T 'switchingTo') -f [string]$State.PlaylistName) }
        'targetPending'   { return T 'targetPending' }
        'verifyFailed'    { return T 'verifyFailed' }
        'cooldown'        { return T 'cooldown' }
        'cliMissing'      { return T 'cliMissing' }
        'spotifyClosed'   { return T 'spotifyClosed' }
        'nothingPlaying'  { return T 'nothingPlaying' }
        'unknownContext'  { return T 'unknownContext' }
        'noLocalDevice'   { return T 'noLocalDevice' }
        'otherDevice'     { return T 'otherDevice' }
        'deviceInfoError' { return T 'deviceInfoError' }
        'workerError'     { return T 'workerError' }
        'stopped'         { return T 'guardOff' }
        default {
            $status = [string]$State.Status
            if ($status) { return $status }
            return T 'guardActive'
        }
    }
}

$script:Poll = New-Object System.Windows.Threading.DispatcherTimer
$script:Poll.Interval = [TimeSpan]::FromMilliseconds(250)

# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------

function Save-Config {
    try {
        $obj = [ordered]@{
            playlistUri          = $script:Config.playlistUri
            playlistName         = $script:Config.playlistName
            checkIntervalSeconds = [int]$script:Config.checkIntervalSeconds
            autoShuffle          = [bool]$script:Config.autoShuffle
            repeatContext        = [bool]$script:Config.repeatContext
            skipAds              = [bool]$script:Config.skipAds
            selectMode           = [string]$script:Config.selectMode
            language             = [string]$script:Config.language
            pinnedPlaylists      = @($script:Config.pinnedPlaylists)
        }
        ($obj | ConvertTo-Json) | Set-Content -LiteralPath ($script:ConfigPath + '.tmp') -Encoding UTF8
        Move-Item -LiteralPath ($script:ConfigPath + '.tmp') -Destination $script:ConfigPath -Force
    } catch {
        Write-EngineLog "config.json kaydedilemedi: $($_.Exception.Message)" 'WARN'
        Remove-Item -LiteralPath ($script:ConfigPath + '.tmp') -Force -ErrorAction SilentlyContinue
    }
}

function Test-Autostart {
    if (-not (Test-Path -LiteralPath $script:StartupLnk)) { return $false }
    try {
        $shell = New-Object -ComObject WScript.Shell
        $sc = $shell.CreateShortcut($script:StartupLnk)
        return ($sc.Arguments -like '*Start.vbs*')
    } catch {
        return $true
    }
}

function Set-Autostart {
    param([bool]$Enable)

    if ($Enable) {
        $wscript = Join-Path $env:WINDIR 'System32\wscript.exe'
        $launcher = Join-Path $script:Root 'Start.vbs'

        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($script:StartupLnk)
        $shortcut.TargetPath = $wscript
        $shortcut.Arguments = '"' + $launcher + '"'
        $shortcut.WorkingDirectory = $script:Root
        $shortcut.Description = 'Spotify List Locker'
        $shortcut.IconLocation = (Join-Path $script:Root 'spotify.ico')
        $shortcut.Save()
        Write-EngineLog 'Başlangıç kısayolu oluşturuldu.'
    } else {
        if (Test-Path -LiteralPath $script:StartupLnk) {
            Remove-Item -LiteralPath $script:StartupLnk -Force
        }
        Write-EngineLog 'Başlangıç kısayolu kaldırıldı.'
    }
}

function Set-BtnVisual {
    param([ValidateSet('off', 'on', 'busy')][string]$Mode)

    if ($script:BtnMode -eq $Mode) { return }
    $script:BtnMode = $Mode

    switch ($Mode) {
        'on' {
            $script:ToggleBtn.CommandParameter = 'on'
            $script:Glyph.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#FFFFFF'))
            $script:BtnText.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#DFF7E7'))
            $script:BtnLabelKey = 'btnStop'
            $script:BtnText.Text = T 'btnStop'
        }
        'busy' {
            $script:ToggleBtn.CommandParameter = 'busy'
            $script:Glyph.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#C9A227'))
            $script:BtnText.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#C9A227'))
        }
        default {
            $script:ToggleBtn.CommandParameter = 'off'
            $script:Glyph.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#6E6E78'))
            $script:BtnText.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#9A9AA3'))
            $script:BtnLabelKey = 'btnStart'
            $script:BtnText.Text = T 'btnStart'
        }
    }
}

function Set-BtnBusyText {
    param([ValidateSet('starting', 'stopping')][string]$Kind)

    if ($Kind -eq 'stopping') {
        $script:BtnLabelKey = 'btnStopping'
        $script:BtnText.Text = T 'btnStopping'
    } else {
        $script:BtnLabelKey = 'btnStarting'
        $script:BtnText.Text = T 'btnStarting'
    }
}

function Set-ModeVisual {
    param(
        [ValidateSet('random', 'sequential')][string]$Mode,
        [switch]$Initial
    )

    if (-not $Initial) { $script:Loading = $true }
    try {
        $script:ModeRandomChk.IsChecked = ($Mode -eq 'random')
        $script:ModeSeqChk.IsChecked = ($Mode -eq 'sequential')
    } finally {
        if (-not $Initial) { $script:Loading = $false }
    }
}

function Update-IdleText {
    if ($script:ListState -eq 'error' -and -not $script:WorkerState) {
        $script:StatusTitle.Text = T 'spotifyClosed'
        $script:StatusSub.Text = T 'spotifyClosedSub'
        $script:StatusStats.Text = ''
        return
    }
    if ($script:SelectedName) {
        $script:StatusTitle.Text = T 'guardOff'
        $script:StatusSub.Text = ((T 'targetStart') -f $script:SelectedName)
    } else {
        $script:StatusTitle.Text = T 'pickList'
        $script:StatusSub.Text = T 'pickAbove'
    }
    $script:StatusStats.Text = ''
}

function Show-Hint {
    param([string]$Text)
    $script:StatusSub.Text = $Text
    $script:HintUntil = (Get-Date).AddSeconds(2.5)
}

# Gorsel agacta ust ogeyi bulur (sabitleme dugmesi gibi sablon icindeki ogeler icin).
function Find-VisualAncestor {
    param($Element, [Type]$Type)

    $cur = $Element
    while ($cur) {
        if ($cur -is $Type) { return $cur }
        try { $cur = [System.Windows.Media.VisualTreeHelper]::GetParent($cur) } catch { return $null }
    }
    return $null
}

function Apply-Filter {
    $query = $script:SearchBox.Text.Trim()
    $filtered = New-Object System.Collections.ArrayList

    foreach ($pl in $script:AllPlaylists) {
        if (-not $query) {
            [void]$filtered.Add($pl)
        } elseif (([string]$pl.Name).IndexOf($query, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            [void]$filtered.Add($pl)
        }
    }

    $items = @($filtered | ForEach-Object {
        $isPinned = $false
        foreach ($pinUri in @($script:Config.pinnedPlaylists)) {
            if ([string]$pinUri -ceq [string]$_.Uri) { $isPinned = $true; break }
        }
        [pscustomobject]@{
            Name   = $_.Name
            Uri    = $_.Uri
            Info   = T 'playlistInfo'
            Pinned = $isPinned
            PinTip = if ($isPinned) { T 'pinRemove' } else { T 'pinAdd' }
        }
    })

    # Sabitlenen listeler en ustte (Spotify'daki gibi); kendi iclerinde liste sirasi korunur.
    $items = @(@($items | Where-Object { $_.Pinned }) + @($items | Where-Object { -not $_.Pinned }))

    $script:PlaylistList.ItemsSource = $items

    # Seçimi koru
    if ($script:SelectedUri) {
        $sel = $items | Where-Object { $_.Uri -eq $script:SelectedUri } | Select-Object -First 1
        if ($sel) {
            $script:PlaylistList.SelectedItem = $sel
            try { $script:PlaylistList.ScrollIntoView($sel) } catch {}
        }
    }

    # Boş durum metni
    if ($script:ListState -eq 'loading' -or $script:ListState -eq 'idle') {
        $script:ListEmptyText.Text = T 'loadingLists'
        $script:ListEmptyText.Visibility = 'Visible'
    } elseif ($script:ListState -eq 'error') {
        $script:ListEmptyText.Text = $script:ListErrorMessage
        $script:ListEmptyText.Visibility = 'Visible'
    } elseif ($items.Count -eq 0) {
        $script:ListEmptyText.Text = if ($query) { T 'noMatch' } else { T 'noPlaylists' }
        $script:ListEmptyText.Visibility = 'Visible'
    } else {
        $script:ListEmptyText.Visibility = 'Collapsed'
    }

    $script:SearchHint.Visibility = if ($script:SearchBox.Text.Length -eq 0) { 'Visible' } else { 'Collapsed' }
}

function Refresh-Playlists {
    if ($script:Refreshing) { return }
    $script:Refreshing = $true
    try {
        Refresh-PlaylistsCore
    } finally {
        $script:Refreshing = $false
    }
}

function Refresh-PlaylistsCore {
    $script:ListState = 'loading'
    Apply-Filter

    $items = @()
    try {
        $items = @(Get-Playlists)
        $script:ListState = 'ok'
        Write-EngineLog ("Çalma listeleri yüklendi: {0} adet" -f $items.Count)
    } catch {
        $script:ListState = 'error'
        $script:ListErrorMessage = T 'playlistsError'
        Write-EngineLog "Listeler yüklenemedi: $($_.Exception.Message)" 'WARN'
    }

    $script:AllPlaylists = $items
    Apply-Filter

    # İlk çalıştırma (config.json yok): varsayılan liste bu hesapta yoksa
    # kullanıcının ilk listesini hedef seç. Böylece taşınabilir paket başka
    # hesaplarda da doğrudan kullanılabilir. Spotify kapalı olsa bile
    # config.json dosyası mutlaka oluşturulur.
    if ($script:IsFirstRun) {
        $script:IsFirstRun = $false
        if ($items.Count -gt 0) {
            $match = $items | Where-Object { [string]$_.Uri -ceq [string]$script:SelectedUri } | Select-Object -First 1
            if (-not $match) {
                $first = $items[0]
                $script:SelectedUri = [string]$first.Uri
                $script:SelectedName = [string]$first.Name
                $script:Config.playlistUri = $script:SelectedUri
                $script:Config.playlistName = $script:SelectedName
                Write-EngineLog ("İlk çalıştırma: hedef liste seçildi: {0}" -f $script:SelectedName)
            }
        }
        Save-Config
        Apply-Filter
        Write-EngineLog 'İlk çalıştırma: config.json kaydedildi.'
    }

    if (-not $script:WorkerState) {
        Update-IdleText
    }
}

function Get-PlaylistTracks {
    param([Parameter(Mandatory = $true)][string]$PlaylistUri)

    $result = Invoke-Cli -Arguments @('playlist', 'get', $PlaylistUri, '--format', 'json')
    if (-not $result.Text) { return @() }

    $obj = $result.Text | ConvertFrom-Json
    if (-not $obj) { return @() }

    $entries = @()
    if ($obj.PSObject.Properties.Name -contains 'tracks') {
        $entries = @($obj.tracks)
    } elseif ($obj.PSObject.Properties.Name -contains 'items') {
        $entries = @($obj.items)
    } elseif ($obj -is [System.Array]) {
        $entries = @($obj)
    }

    $ordered = @($entries | Where-Object { $_ -and ([string]$_.uri) -cmatch '^spotify:track:[A-Za-z0-9]{22}$' } |
        Sort-Object -Property position)

    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $out = New-Object System.Collections.ArrayList

    foreach ($entry in $ordered) {
        $uri = [string]$entry.uri
        if (-not $seen.Add($uri)) { continue }

        $artist = ''
        if ($entry.PSObject.Properties.Name -contains 'artists' -and $entry.artists) {
            $artist = (@($entry.artists) | ForEach-Object { [string]$_ }) -join ', '
        }

        $item = New-Object TrackItem
        $item.Name = [string]$entry.name
        $item.Artist = $artist
        $item.Uri = $uri
        $item.Badge = T 'badge'
        $item.IsPlaying = $false
        [void]$out.Add($item)
    }

    return $out.ToArray()
}

function Update-TracksTexts {
    switch ([string]$script:TracksState) {
        'idle' {
            $script:TracksHeader.Text = T 'tracksHeader'
            $script:TracksSub.Text = T 'tracksSubPick'
            $script:TracksEmptyText.Text = T 'tracksEmptyPick'
            $script:TracksEmptyText.Visibility = 'Visible'
        }
        'loading' {
            $script:TracksHeader.Text = $script:SelectedName
            $script:TracksSub.Text = T 'tracksLoading'
            $script:TracksEmptyText.Text = T 'tracksLoading'
            $script:TracksEmptyText.Visibility = 'Visible'
        }
        'error' {
            $script:TracksHeader.Text = $script:SelectedName
            $script:TracksSub.Text = T 'tracksUnavailable'
            $script:TracksEmptyText.Text = T 'tracksError'
            $script:TracksEmptyText.Visibility = 'Visible'
        }
        default {
            $script:TracksHeader.Text = $script:SelectedName
            $script:TracksSub.Text = ((T 'tracksCount') -f $script:TracksCount)
            if ($script:TracksCount -eq 0) {
                $script:TracksEmptyText.Text = T 'tracksNoItems'
                $script:TracksEmptyText.Visibility = 'Visible'
            } else {
                $script:TracksEmptyText.Visibility = 'Collapsed'
            }
        }
    }
}

function Refresh-Tracks {
    if ($script:TracksLoading) { return }

    if (-not $script:SelectedUri) {
        $script:TrackItems = @()
        $script:TrackList.ItemsSource = @()
        $script:TracksState = 'idle'
        Update-TracksTexts
        return
    }

    $script:TracksLoading = $true
    try {
        $script:TracksState = 'loading'
        $script:TrackList.ItemsSource = @()
        $script:TrackItems = @()
        Update-TracksTexts

        # Yukleme metni hemen cizilsin (CLI cagrisi beklerken).
        try { $window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Render) } catch {}

        $items = @()
        try {
            $items = @(Get-PlaylistTracks -PlaylistUri $script:SelectedUri)
        } catch {
            $script:TracksState = 'error'
            Update-TracksTexts
            Write-EngineLog "Şarkı listesi alınamadı: $($_.Exception.Message)" 'WARN'
            return
        }

        $script:TrackItems = $items
        $script:TrackList.ItemsSource = $items
        $script:TracksCount = @($items).Count
        $script:TracksState = 'ok'
        Update-TracksTexts

        $script:LastHighlightUri = ''
    } finally {
        $script:TracksLoading = $false
    }
}

function Update-NowPlayingHighlight {
    param([string]$TrackUri)

    $items = @($script:TrackItems)
    if ($items.Count -eq 0) { return }
    if ([string]$TrackUri -eq [string]$script:LastHighlightUri) { return }
    $script:LastHighlightUri = [string]$TrackUri

    foreach ($item in $items) {
        $should = ($TrackUri -and $item.Uri -eq $TrackUri)
        if ([bool]$item.IsPlaying -ne [bool]$should) { $item.IsPlaying = $should }
    }
}

# ---------------------------------------------------------------------------
# Panelden sarki degistirme
# ---------------------------------------------------------------------------

# Hedef sarkinin kuyruktaki (next_tracks) 0-tabanli indeksini doner; yoksa -1.
function Get-TrackQueueIndex {
    param([string]$TrackUri)

    $queue = $null
    try { $queue = Get-QueueInfo } catch { return -1 }
    if (-not $queue) { return -1 }

    $next = @($queue.next_tracks)
    for ($i = 0; $i -lt $next.Count; $i++) {
        if (([string]$next[$i].uri) -eq $TrackUri) { return $i }
    }
    return -1
}

# Hedefi kuyrugun basina tasir ve dogrular (move/next yarisina karsi).
# Basariliysa $true; hedef kuyrukta yoksa veya tasima dogrulanamazsa $false.
function Move-TrackToQueueHead {
    param([string]$TrackUri)

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $idx = Get-TrackQueueIndex -TrackUri $TrackUri
        if ($idx -eq 0) { return $true }
        if ($idx -lt 0) { return $false }

        try {
            [void](Invoke-Cli -Arguments @('queue', 'move', [string]$idx, '0'))
        } catch {
            Write-EngineLog "Kuyruk taşıma başarısız: $($_.Exception.Message)" 'WARN'
            return $false
        }

        Start-Sleep -Milliseconds 350
        if ((Get-TrackQueueIndex -TrackUri $TrackUri) -eq 0) { return $true }
    }

    return $false
}

function Start-TrackPlayback {
    param($Item)

    if (-not $Item) { return }
    $uri = [string]$Item.Uri
    $name = [string]$Item.Name

    # Baska bir sarki bekleniyorsa sifirla; ayni sarki icin deneme sayaci korunur.
    if ($script:PendingTrackUri -ne $uri) {
        $script:PendingTrackUri = ''
        $script:PendingTrackTries = 0
    }

    try {
        # Zaten calan sarki mi?
        $np = $null
        try { $np = Get-NowPlaying } catch {}

        if ($np -and [string]$np.uri -eq $uri) {
            $script:PendingTrackUri = ''
            $script:PendingTrackTries = 0
            if ([bool]$np.is_playing) {
                Show-Hint ((T 'trackHintPlaying') -f $name)
                return
            }
            [void](Invoke-Cli -Arguments @('play'))
            Show-Hint ((T 'trackHintResumed') -f $name)
            return
        }

        # 1) Mevcut kuyrukta bul ve basina tasi (baglam korunur; tasima dogrulanir).
        $headReady = Move-TrackToQueueHead -TrackUri $uri

        # 2) Bulunamadi/dogrulanamadiysa listeyi bastan baslat (sirali), tekrar dene.
        if (-not $headReady) {
            Write-EngineLog ("Kuyruk doğrulaması başarısız; liste yeniden başlatılıp denenecek: {0}" -f $name) 'WARN'
            [void](Invoke-Cli -Arguments @('shuffle', 'off') -IgnoreExitCode)
            [void](Invoke-Cli -Arguments @('play', $script:SelectedUri))
            Start-Sleep -Milliseconds 1200
            $headReady = Move-TrackToQueueHead -TrackUri $uri
        }

        if ($headReady) {
            $skipped = $true
            try {
                [void](Invoke-Cli -Arguments @('next'))
            } catch {
                $skipped = $false
            }

            if ($skipped) {
                if ($np -and -not [bool]$np.is_playing) {
                    [void](Invoke-Cli -Arguments @('play'))
                }
                Show-Hint ((T 'trackHintSwitching') -f $name)

                # Gecis sonrasi dogrulama (yalnizca gunluge yazar; tekrar denemez).
                Start-Sleep -Milliseconds 700
                $after = $null
                try { $after = Get-NowPlaying } catch {}
                if ($after -and ([string]$after.uri) -ne $uri) {
                    Start-Sleep -Milliseconds 1200
                    try { $after = Get-NowPlaying } catch {}
                }
                if ($after -and ([string]$after.uri) -ne $uri) {
                    Write-EngineLog ("Uyarı: panel geçişi doğrulanamadı ({0}); çalan: {1}" -f $name, [string]$after.description) 'WARN'
                }
            } else {
                # Reklam sirasinda Free hesap atlayamaz; reklam bitince otomatik dene.
                $script:PendingTrackUri = $uri
                $script:PendingTrackName = $name
                $script:PendingTrackRetryAt = (Get-Date).AddSeconds(20)
                Show-Hint ((T 'trackHintQueued') -f $name)
                Write-EngineLog ("Şarkı hemen çalınamadı (reklam olabilir); reklam bitince otomatik denenecek: {0}" -f $name) 'WARN'
                return
            }
        } else {
            # 3) Son care: sarkiyi dogrudan cal (baglam degisirse kalkan duzeltir).
            [void](Invoke-Cli -Arguments @('play', $uri))
            Show-Hint ((T 'trackHintFallback') -f $name)
        }

        Write-EngineLog ("Panelden şarkı seçildi: {0} ({1})" -f $name, $uri)
        Update-NowPlayingHighlight -TrackUri $uri
        $script:PendingTrackUri = ''
        $script:PendingTrackTries = 0
    } catch {
        if ($script:PendingTrackUri -ne $uri) {
            $script:PendingTrackTries = 0
        }
        $script:PendingTrackUri = $uri
        $script:PendingTrackName = $name
        $script:PendingTrackRetryAt = (Get-Date).AddSeconds(20)
        Show-Hint ((T 'trackHintFailed') -f $name)
        Write-EngineLog "Şarkı değiştirme hatası: $($_.Exception.Message)" 'WARN'
    }
}

# ---------------------------------------------------------------------------
# Dil (TR/EN)
# ---------------------------------------------------------------------------

function Set-LangVisual {
    param([ValidateSet('tr', 'en')][string]$Lang)

    $script:LangTrChk.IsChecked = ($Lang -eq 'tr')
    $script:LangEnChk.IsChecked = ($Lang -eq 'en')
}

function Set-Language {
    param([ValidateSet('tr', 'en')][string]$Lang)

    $changed = ([string]$script:Config.language -ne $Lang)
    $script:Config.language = $Lang

    $script:Loading = $true
    try { Set-LangVisual -Lang $Lang } finally { $script:Loading = $false }

    if ($changed) {
        Save-Config
        Write-EngineLog ("Arayüz dili değişti: {0}" -f $Lang)
    }
    Apply-Language
}

function Apply-Language {
    $script:Lang = [string]$script:Config.language

    # Statik metinler
    $script:TitleSub.Text = (T 'windowSub') + ' · v' + $script:AppVersion
    $script:MinBtn.ToolTip = T 'tipMin'
    $script:CloseBtn.ToolTip = T 'tipClose'
    $script:SettingsBtn.ToolTip = T 'tipSettings'
    $script:SearchHint.Text = T 'searchHint'
    $script:RefreshBtn.ToolTip = T 'tipRefresh'
    $script:ModeLabel.Text = T 'modeLabel'
    $script:ModeRandomChk.Content = T 'modeRandom'
    $script:ModeRandomChk.ToolTip = T 'tipModeRandom'
    $script:ModeSeqChk.Content = T 'modeSeq'
    $script:ModeSeqChk.ToolTip = T 'tipModeSeq'
    $script:ShuffleChk.Content = T 'optShuffle'
    $script:ShuffleChk.ToolTip = T 'tipShuffle'
    $script:RepeatChk.Content = T 'optRepeat'
    $script:RepeatChk.ToolTip = T 'tipRepeat'
    $script:AdsChk.Content = T 'optAds'
    $script:AdsChk.ToolTip = T 'tipAds'
    $script:AutostartChk.Content = T 'optAutostart'
    $script:AutostartChk.ToolTip = T 'tipAutostart'
    $script:FooterText.Text = T 'footer'

    # Ayarlar paneli
    $script:SettingsTitle.Text = T 'settingsTitle'
    $script:SettingsCloseBtn.ToolTip = T 'tipSettingsClose'
    $script:LangLabel.Text = T 'langLabel'
    $script:LangTrChk.Content = 'Türkçe'
    $script:LangTrChk.ToolTip = T 'tipLangTr'
    $script:LangEnChk.Content = 'English'
    $script:LangEnChk.ToolTip = T 'tipLangEn'
    $script:LangNote.Text = T 'langNote'
    $script:SettingsNote.Text = T 'settingsNote'
    $script:SettingsVersion.Text = ((T 'settingsVersion') -f $script:AppVersion)

    # Buyuk buton etiketi
    if ($script:BtnLabelKey) { $script:BtnText.Text = T $script:BtnLabelKey }

    # Arama ipucu
    $script:SearchHint.Visibility = if ($script:SearchBox.Text.Length -eq 0) { 'Visible' } else { 'Collapsed' }

    # Listeler ve sarkilar
    Apply-Filter
    Update-TracksTexts

    # Durum satirlari (kalkan kapaliysa)
    $s = $script:WorkerState
    if (-not $s -or $s.WorkerExited) {
        Update-IdleText
    }

    # Sarki rozetleri
    foreach ($item in @($script:TrackItems)) { $item.Badge = T 'badge' }
}

function Sync-Options {
    if ($script:WorkerState -and -not $script:WorkerState.WorkerExited) {
        $script:WorkerState.AutoShuffle = [bool]$script:Config.autoShuffle
        $script:WorkerState.RepeatContext = [bool]$script:Config.repeatContext
        $script:WorkerState.SkipAds = [bool]$script:Config.skipAds
        $script:WorkerState.SelectMode = [string]$script:Config.selectMode
    }
}

# ---------------------------------------------------------------------------
# Worker (arka plan koruma döngüsü)
# ---------------------------------------------------------------------------

function Start-Worker {
    $state = [hashtable]::Synchronized(@{
        StopRequested        = $false
        Active               = $false
        WorkerExited         = $false
        Status               = 'Başlatılıyor...'
        StatusKey            = 'starting'
        TrackInfo            = ''
        Corrections          = 0
        LastCorrectionText   = ''
        LastError            = ''
        PlaylistUri          = [string]$script:Config.playlistUri
        PlaylistName         = [string]$script:Config.playlistName
        AutoShuffle          = [bool]$script:Config.autoShuffle
        RepeatContext        = [bool]$script:Config.repeatContext
        SkipAds              = [bool]$script:Config.skipAds
        SelectMode           = [string]$script:Config.selectMode
        ForceSwitch          = $false
        TrackUri             = ''
        CheckIntervalSeconds = [int]$script:Config.checkIntervalSeconds
        Root                 = $script:Root
    })

    $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.ThreadOptions = 'ReuseThread'
    $rs.Open()

    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($State, $EnginePath)
        . $EnginePath
        Start-EngineWorker -State $State
    }).AddArgument($state).AddArgument($script:EnginePath)

    $script:WorkerState = $state
    $script:WorkerRS = $rs
    $script:WorkerPS = $ps
    $script:WorkerHandle = $ps.BeginInvoke()
}

function Clear-Worker {
    try { if ($script:WorkerPS) { $script:WorkerPS.Dispose() } } catch {}
    try { if ($script:WorkerRS) { $script:WorkerRS.Dispose() } } catch {}
    $script:WorkerPS = $null
    $script:WorkerRS = $null
    $script:WorkerHandle = $null
    $script:WorkerState = $null
}

function Request-StopWorker {
    if ($script:WorkerState -and -not $script:WorkerState.WorkerExited) {
        $script:WorkerState.StopRequested = $true
    }
}

function Toggle-PlaylistPin {
    param($Item)

    if (-not $Item) { return }
    $uri = [string]$Item.Uri
    if (-not $uri) { return }

    $pins = New-Object System.Collections.ArrayList
    foreach ($u in @($script:Config.pinnedPlaylists)) { [void]$pins.Add([string]$u) }

    $removed = $false
    for ($i = 0; $i -lt $pins.Count; $i++) {
        if ([string]$pins[$i] -ceq $uri) { [void]$pins.RemoveAt($i); $removed = $true; break }
    }
    if (-not $removed) { [void]$pins.Add($uri) }

    $script:Config.pinnedPlaylists = @($pins)
    Save-Config
    Apply-Filter

    if ($removed) {
        Write-EngineLog ("Liste sabitlemesi kaldırıldı: {0}" -f [string]$Item.Name)
    } else {
        Write-EngineLog ("Liste sabitlendi: {0}" -f [string]$Item.Name)
    }
}

# ---------------------------------------------------------------------------
# Olaylar
# ---------------------------------------------------------------------------

$script:PinHandledAt = [DateTime]::MinValue

$script:TitleBar.Add_MouseLeftButtonDown({
    try { $window.DragMove() } catch {}
})

$script:MinBtn.Add_Click({
    try { $window.WindowState = 'Minimized' } catch {}
})

$script:CloseBtn.Add_Click({
    try {
        Request-StopWorker
        $deadline = (Get-Date).AddSeconds(1.5)
        while ($script:WorkerState -and -not $script:WorkerState.WorkerExited -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 80
        }
    } catch {}
    $window.Close()
})

$script:SearchBox.Add_TextChanged({
    Apply-Filter
})

$script:RefreshBtn.Add_Click({
    Write-EngineLog 'Listeler yenileniyor (kullanıcı).'
    Refresh-Playlists
    Refresh-Tracks
})

# --- Ayarlar paneli ---
$script:SettingsBtn.Add_Click({
    try { $script:SettingsOverlay.Visibility = 'Visible' } catch {}
})

$script:SettingsCloseBtn.Add_Click({
    try { $script:SettingsOverlay.Visibility = 'Collapsed' } catch {}
})

$script:SettingsBackdrop.Add_MouseLeftButtonDown({
    try { $script:SettingsOverlay.Visibility = 'Collapsed' } catch {}
})

# Esc tusuyla ayarlari kapat
$window.Add_KeyDown({
    param($sender, $e)
    try {
        if ($e.Key -eq [System.Windows.Input.Key]::Escape -and $script:SettingsOverlay.Visibility -eq 'Visible') {
            $script:SettingsOverlay.Visibility = 'Collapsed'
            $e.Handled = $true
        }
    } catch {}
})

# --- Dil secimi ---
$script:LangTrChk.Add_Checked({
    if ($script:Loading) { return }
    Set-Language -Lang 'tr'
})
$script:LangTrChk.Add_Unchecked({
    if ($script:Loading) { return }
    # Segment bos kalmasin: secili dil geri gelsin.
    Set-Language -Lang 'tr'
})
$script:LangEnChk.Add_Checked({
    if ($script:Loading) { return }
    Set-Language -Lang 'en'
})
$script:LangEnChk.Add_Unchecked({
    if ($script:Loading) { return }
    Set-Language -Lang 'en'
})

# --- Sarki listesinde tiklayinca sarkiyi degistir ---
$script:TrackList.Add_PreviewMouseLeftButtonDown({
    param($sender, $e)
    try {
        $container = [System.Windows.Controls.ItemsControl]::ContainerFromElement($script:TrackList, $e.OriginalSource)
        if ($container -is [System.Windows.Controls.ListBoxItem]) {
            $script:TrackList.SelectedItem = $container.DataContext
            Start-TrackPlayback -Item $container.DataContext
        }
    } catch {
    }
})

# Fare tiklamasi her kosulda secim yapsin (saglamlastirma).
$script:PlaylistList.Add_PreviewMouseLeftButtonDown({
    param($sender, $e)
    try {
        # Sabitleme dugmesine tiklamak hedef listeyi degistirmesin.
        $btn = Find-VisualAncestor -Element $e.OriginalSource -Type ([System.Windows.Controls.Button])
        if ($btn -and [string]$btn.Tag -eq 'pin') {
            $e.Handled = $true
            $script:PinHandledAt = Get-Date
            Toggle-PlaylistPin -Item $btn.DataContext
            return
        }

        $container = [System.Windows.Controls.ItemsControl]::ContainerFromElement($script:PlaylistList, $e.OriginalSource)
        if ($container -is [System.Windows.Controls.ListBoxItem]) {
            if (-not [object]::ReferenceEquals($script:PlaylistList.SelectedItem, $container.DataContext)) {
                $script:PlaylistList.SelectedItem = $container.DataContext
            }
        }
    } catch {
    }
})

# Liste sabitleme: satirdaki pin dugmesi (Spotify'daki gibi sabitlenenler en ustte).
$script:PlaylistList.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($sender, $e)
    try {
        $btn = Find-VisualAncestor -Element $e.OriginalSource -Type ([System.Windows.Controls.Button])
        if (-not $btn -or [string]$btn.Tag -ne 'pin') { return }

        # Fare tıklaması Preview aşamasında işlendi; klavye tıklaması için
        # yalnızca kısa süre içinde ikinci kez tetiklenmeyi engelle.
        if (((Get-Date) - $script:PinHandledAt).TotalMilliseconds -lt 500) { return }
        Toggle-PlaylistPin -Item $btn.DataContext
    } catch {
    }
})

$script:PlaylistList.Add_SelectionChanged({
    try {
        $sel = $script:PlaylistList.SelectedItem
        if (-not $sel) { return }

        $newUri = [string]$sel.Uri
        $newName = [string]$sel.Name
        $changed = ($newUri -ne [string]$script:SelectedUri)

        $script:SelectedUri = $newUri
        $script:SelectedName = $newName

        if (-not $changed) { return }

        $script:Config.playlistUri = $script:SelectedUri
        $script:Config.playlistName = $script:SelectedName
        Save-Config
        Write-EngineLog ("Hedef liste seçildi: {0}" -f $script:SelectedName)

        if ($script:WorkerState -and -not $script:WorkerState.WorkerExited) {
            $script:WorkerState.PlaylistUri = $script:SelectedUri
            $script:WorkerState.PlaylistName = $script:SelectedName
            $script:WorkerState.ForceSwitch = $true
            $script:StatusSub.Text = ((T 'switchingTo') -f $script:SelectedName)
        } else {
            Update-IdleText
        }

        Refresh-Tracks
    } catch {
        Write-EngineLog "Liste seçimi işlenemedi: $($_.Exception.Message)" 'ERROR'
    }
})

$script:ToggleBtn.Add_Click({
    $s = $script:WorkerState

    if ($s -and -not $s.WorkerExited) {
        if (-not $s.StopRequested) {
            Request-StopWorker
            Set-BtnVisual 'busy'
            Set-BtnBusyText -Kind 'stopping'
            $script:StatusTitle.Text = T 'stopping'
            $script:StatusSub.Text = T 'stoppingSub'
            $script:StatusStats.Text = ''
        }
        return
    }

    if (-not $script:SelectedUri) {
        Show-Hint (T 'hintPickFirst')
        return
    }

    $script:Config.playlistUri = $script:SelectedUri
    $script:Config.playlistName = $script:SelectedName

    Start-Worker
    $script:BtnMode = ''
    Set-BtnVisual 'busy'
    Set-BtnBusyText -Kind 'starting'
    $script:StatusTitle.Text = T 'starting'
    $script:StatusSub.Text = $script:SelectedName
    $script:StatusStats.Text = ''
})

$script:ShuffleChk.Add_Checked({
    if ($script:Loading) { return }
    $script:Config.autoShuffle = $true
    Save-Config
    Sync-Options
})
$script:ShuffleChk.Add_Unchecked({
    if ($script:Loading) { return }
    $script:Config.autoShuffle = $false
    Save-Config
    Sync-Options
})

$script:RepeatChk.Add_Checked({
    if ($script:Loading) { return }
    $script:Config.repeatContext = $true
    Save-Config
    Sync-Options
})
$script:RepeatChk.Add_Unchecked({
    if ($script:Loading) { return }
    $script:Config.repeatContext = $false
    Save-Config
    Sync-Options
})

$script:AdsChk.Add_Checked({
    if ($script:Loading) { return }
    $script:Config.skipAds = $true
    Save-Config
    Sync-Options
})
$script:AdsChk.Add_Unchecked({
    if ($script:Loading) { return }
    $script:Config.skipAds = $false
    Save-Config
    Sync-Options
})

# Secim modu: Rastgele / Sirali (tek secim, fare ile tıklanır)
$script:ModeRandomChk.Add_Checked({
    if ($script:Loading) { return }
    $script:Config.selectMode = 'random'
    Set-ModeVisual 'random'
    Save-Config
    Sync-Options
    Write-EngineLog 'Seçim modu: Rastgele (her düzeltmede rastgele şarkı)'
    Show-Hint (T 'hintModeRandom')
})
$script:ModeRandomChk.Add_Unchecked({
    if ($script:Loading) { return }
    # Segment bos kalmasin: rastgele secili kalsin.
    if ($script:Config.selectMode -ne 'random') {
        $script:Config.selectMode = 'random'
        Save-Config
        Sync-Options
    }
    Set-ModeVisual 'random'
    Write-EngineLog 'Seçim modu: Rastgele'
    Show-Hint (T 'hintModeRandom')
})
$script:ModeSeqChk.Add_Checked({
    if ($script:Loading) { return }
    $script:Config.selectMode = 'sequential'
    Set-ModeVisual 'sequential'
    Save-Config
    Sync-Options
    Write-EngineLog 'Seçim modu: Sıralı (liste sırayla çalar)'
    Show-Hint (T 'hintModeSeq')
})
$script:ModeSeqChk.Add_Unchecked({
    if ($script:Loading) { return }
    if ($script:Config.selectMode -ne 'sequential') {
        $script:Config.selectMode = 'sequential'
        Save-Config
        Sync-Options
    }
    Set-ModeVisual 'sequential'
    Write-EngineLog 'Seçim modu: Sıralı'
    Show-Hint (T 'hintModeSeq')
})

$script:AutostartChk.Add_Checked({
    if ($script:Loading) { return }
    try {
        Set-Autostart -Enable $true
    } catch {
        Write-EngineLog "Başlangıç ayarı hatası: $($_.Exception.Message)" 'ERROR'
    }
})
$script:AutostartChk.Add_Unchecked({
    if ($script:Loading) { return }
    try {
        Set-Autostart -Enable $false
    } catch {
        Write-EngineLog "Başlangıç ayarı hatası: $($_.Exception.Message)" 'ERROR'
    }
})

$script:Poll.Add_Tick({
    try {
        # Reklam/gecici hata sonrasi bekleyen sarki: otomatik tekrar dene
        if ($script:PendingTrackUri -and (Get-Date) -ge $script:PendingTrackRetryAt) {
            $script:PendingTrackTries = [int]$script:PendingTrackTries + 1
            if ($script:PendingTrackTries -gt 12) {
                Write-EngineLog ("Bekleyen şarkı denemesi bırakıldı: {0}" -f $script:PendingTrackName) 'WARN'
                $script:PendingTrackUri = ''
                $script:PendingTrackTries = 0
            } else {
                $npPending = $null
                try { $npPending = Get-NowPlaying } catch {}
                if (-not $npPending -or ([string]$npPending.uri -clike 'spotify:ad:*')) {
                    $script:PendingTrackRetryAt = (Get-Date).AddSeconds(15)
                } else {
                    $pendingItem = [pscustomobject]@{ Uri = [string]$script:PendingTrackUri; Name = [string]$script:PendingTrackName }
                    Start-TrackPlayback -Item $pendingItem
                }
            }
        }

        $s = $script:WorkerState
        if (-not $s) { return }

        if ($s.WorkerExited) {
            $lastKey = Get-WorkerStatusKey -State $s
            Clear-Worker
            Update-NowPlayingHighlight -TrackUri ''
            Set-BtnVisual 'off'
            if ($lastKey -and $lastKey -ne 'stopped') {
                $script:StatusTitle.Text = T 'guardOff'
                $script:StatusSub.Text = Get-WorkerStatusText -State $s
            } else {
                Update-IdleText
            }
            return
        }

        if ($s.StopRequested) {
            Set-BtnVisual 'busy'
            return
        }

        if (-not $s.Active) {
            Set-BtnVisual 'busy'
            return
        }

        Set-BtnVisual 'on'
        $script:StatusTitle.Text = T 'guardActive'

        $sub = Get-WorkerStatusText -State $s
        if ((Get-Date) -lt $script:HintUntil) {
            # Kisa bildirim gosteriliyor; durum metnini ezme.
        } else {
            $script:StatusSub.Text = $sub
        }

        $modeText = T 'modeRandom'
        if ([string]$s.SelectMode -eq 'sequential') { $modeText = T 'modeSeq' }
        $stats = ((T 'statsMode') -f $modeText) + ' · ' + ((T 'statsFixes') -f [int]$s.Corrections)
        if ($s.LastCorrectionText) { $stats += ' · ' + ((T 'statsLast') -f $s.LastCorrectionText) }
        $script:StatusStats.Text = $stats
        Update-NowPlayingHighlight -TrackUri ([string]$s.TrackUri)
    } catch {
        Write-EngineLog "Arayüz güncelleme hatası: $($_.Exception.Message)" 'ERROR'
    }
})

$window.Add_Loaded({
    try {
        $script:Loading = $true

        $script:ShuffleChk.IsChecked = [bool]$script:Config.autoShuffle
        $script:RepeatChk.IsChecked = [bool]$script:Config.repeatContext
        $script:AdsChk.IsChecked = [bool]$script:Config.skipAds
        $script:AutostartChk.IsChecked = Test-Autostart

        Set-ModeVisual -Mode ([string]$script:Config.selectMode) -Initial
        Set-LangVisual -Lang ([string]$script:Config.language)

        $script:Loading = $false

        Apply-Language
        Set-BtnVisual 'off'
        Update-IdleText
        $script:Poll.Start()

        $window.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [Action]{ Refresh-Playlists }
        ) | Out-Null

        $window.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [Action]{ Refresh-Tracks }
        ) | Out-Null

        Write-EngineLog ("Arayüz başlatıldı. (v{0})" -f $script:AppVersion)
    } catch {
        Write-EngineLog "Arayüz başlangıç hatası: $($_.Exception.Message)" 'ERROR'
    }
})

$window.Add_Closing({
    try {
        Request-StopWorker
        $script:Poll.Stop()
    } catch {}
})

# ---------------------------------------------------------------------------
# Çalıştır
# ---------------------------------------------------------------------------

try {
    $window.ShowDialog() | Out-Null
} finally {
    try { Request-StopWorker } catch {}
    Start-Sleep -Milliseconds 300
    try { Clear-Worker } catch {}
    try { $script:Poll.Stop() } catch {}
    Write-EngineLog 'Arayüz kapatıldı.'
    try { $script:Mutex.ReleaseMutex() } catch {}
    try { $script:Mutex.Dispose() } catch {}
}
