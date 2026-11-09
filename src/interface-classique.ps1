# GameTune - interface graphique. Lancer via "Lancer GameTune.bat".
param([switch]$NoElevate)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'core.ps1')

if (-not $NoElevate -and -not (Test-GTAdmin)) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$($MyInvocation.MyCommand.Path)`""
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
if (-not ('GTRow' -as [type])) {
Add-Type -TypeDefinition @'
public class GTRow {
    public bool Selected { get; set; }
    public string Id { get; set; }
    public string Name { get; set; }
    public string Cat { get; set; }
    public string Status { get; set; }
    public string Desc { get; set; }
    public string Reboot { get; set; }
    public string Extra { get; set; }
    public object Tag { get; set; }
}
'@
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="GameTune" Width="1180" Height="740" MinWidth="980" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#14161B" Foreground="#E6E8EE" FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <SolidColorBrush x:Key="Card" Color="#1C1F26"/>
    <SolidColorBrush x:Key="Line" Color="#2A2E38"/>
    <SolidColorBrush x:Key="Accent" Color="#3DDC97"/>
    <SolidColorBrush x:Key="Muted" Color="#8A90A0"/>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#262A33"/><Setter Property="Foreground" Value="#E6E8EE"/>
      <Setter Property="BorderBrush" Value="#343946"/><Setter Property="Padding" Value="14,7"/><Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#323744"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#2BB57A"/><Setter Property="BorderBrush" Value="#2BB57A"/><Setter Property="Foreground" Value="#0E1512"/><Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#E6E8EE"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#1C1F26"/><Setter Property="Foreground" Value="#E6E8EE"/><Setter Property="BorderBrush" Value="#343946"/><Setter Property="Padding" Value="6,4"/></Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="#1C1F26"/><Setter Property="Foreground" Value="#E6E8EE"/><Setter Property="BorderBrush" Value="#2A2E38"/>
      <Setter Property="RowBackground" Value="#1C1F26"/><Setter Property="AlternatingRowBackground" Value="#20232B"/>
      <Setter Property="GridLinesVisibility" Value="None"/><Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="SelectionMode" Value="Single"/>
      <Setter Property="RowHeight" Value="34"/>
    </Style>
    <Style TargetType="DataGridColumnHeader"><Setter Property="Background" Value="#14161B"/><Setter Property="Foreground" Value="#8A90A0"/><Setter Property="Padding" Value="8,6"/><Setter Property="BorderThickness" Value="0"/></Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="6,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="DataGridCell"><Border Background="{TemplateBinding Background}" Padding="6,0"><ContentPresenter VerticalAlignment="Center"/></Border></ControlTemplate></Setter.Value></Setter>
      <Style.Triggers><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#2C3342"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger></Style.Triggers>
    </Style>
    <Style TargetType="TabItem">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border x:Name="b" Padding="16,11" Margin="8,2" CornerRadius="6" Background="Transparent">
              <ContentPresenter ContentSource="Header" TextElement.Foreground="#C9CDD8" TextElement.FontSize="14"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#262A33"/></Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#20242C"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock"><Setter Property="FontSize" Value="22"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="0,0,0,4"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="Foreground" Value="#8A90A0"/><Setter Property="Margin" Value="0,0,0,14"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
  </Window.Resources>

  <DockPanel>
    <Border DockPanel.Dock="Bottom" Background="#101216" BorderBrush="#2A2E38" BorderThickness="0,1,0,0" Padding="14,6">
      <DockPanel>
        <TextBlock DockPanel.Dock="Right" Foreground="#8A90A0" Text="100 % hors ligne - aucune connexion internet"/>
        <TextBlock x:Name="txtStatus" Foreground="#8A90A0" Text="Prêt"/>
      </DockPanel>
    </Border>

    <TabControl x:Name="tabs" TabStripPlacement="Left" Background="#14161B" BorderThickness="0" Padding="0">
      <TabControl.Template>
        <ControlTemplate TargetType="TabControl">
          <DockPanel>
            <Border DockPanel.Dock="Left" Width="230" Background="#101216" BorderBrush="#2A2E38" BorderThickness="0,0,1,0">
              <StackPanel>
                <TextBlock Text="GameTune" FontSize="22" FontWeight="Bold" Margin="24,22,0,0" Foreground="#3DDC97"/>
                <TextBlock Text="by @eyxes" FontSize="12" Margin="24,2,0,18" Foreground="#8A90A0"/>
                <TabPanel IsItemsHost="True"/>
              </StackPanel>
            </Border>
            <ContentPresenter ContentSource="SelectedContent" Margin="26,22,26,18"/>
          </DockPanel>
        </ControlTemplate>
      </TabControl.Template>

      <!-- Tableau de bord -->
      <TabItem Header="Tableau de bord">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Style="{StaticResource H1}" Text="Tableau de bord"/>
            <TextBlock Style="{StaticResource Sub}" Text="État de votre PC et optimisation en un clic."/>
            <UniformGrid Columns="4" Margin="0,0,0,14">
              <Border Background="{StaticResource Card}" CornerRadius="8" Padding="14" Margin="0,0,10,0">
                <StackPanel><TextBlock Text="Processeur" Foreground="#8A90A0"/><TextBlock x:Name="lblCpu" Text="-" FontSize="26" FontWeight="SemiBold"/><ProgressBar x:Name="pbCpu" Height="5" Maximum="100" Foreground="#3DDC97" Background="#2A2E38" BorderThickness="0"/></StackPanel>
              </Border>
              <Border Background="{StaticResource Card}" CornerRadius="8" Padding="14" Margin="0,0,10,0">
                <StackPanel><TextBlock Text="Carte graphique" Foreground="#8A90A0"/><TextBlock x:Name="lblGpu" Text="-" FontSize="26" FontWeight="SemiBold"/><ProgressBar x:Name="pbGpu" Height="5" Maximum="100" Foreground="#5B9DFF" Background="#2A2E38" BorderThickness="0"/></StackPanel>
              </Border>
              <Border Background="{StaticResource Card}" CornerRadius="8" Padding="14" Margin="0,0,10,0">
                <StackPanel><TextBlock Text="Mémoire" Foreground="#8A90A0"/><TextBlock x:Name="lblRam" Text="-" FontSize="26" FontWeight="SemiBold"/><ProgressBar x:Name="pbRam" Height="5" Maximum="100" Foreground="#F5B94A" Background="#2A2E38" BorderThickness="0"/></StackPanel>
              </Border>
              <Border Background="{StaticResource Card}" CornerRadius="8" Padding="14">
                <StackPanel><TextBlock Text="Réglages recommandés" Foreground="#8A90A0"/><TextBlock x:Name="lblScore" Text="-" FontSize="26" FontWeight="SemiBold"/><ProgressBar x:Name="pbScore" Height="5" Maximum="100" Foreground="#3DDC97" Background="#2A2E38" BorderThickness="0"/></StackPanel>
              </Border>
            </UniformGrid>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
              <Button x:Name="btnQuickBoost" Style="{StaticResource Primary}" Content="Optimisation rapide (recommandées)"/>
              <Button x:Name="btnDashRefresh" Content="Actualiser"/>
            </StackPanel>
          </StackPanel>
          <Border Background="{StaticResource Card}" CornerRadius="8" Padding="16">
            <ScrollViewer VerticalScrollBarVisibility="Auto"><ItemsControl x:Name="icSys">
              <ItemsControl.ItemTemplate><DataTemplate>
                <Grid Margin="0,0,0,8"><Grid.ColumnDefinitions><ColumnDefinition Width="190"/><ColumnDefinition/></Grid.ColumnDefinitions>
                  <TextBlock Text="{Binding Name}" Foreground="#8A90A0"/><TextBlock Grid.Column="1" Text="{Binding Desc}" TextWrapping="Wrap"/>
                </Grid>
              </DataTemplate></ItemsControl.ItemTemplate>
            </ItemsControl></ScrollViewer>
          </Border>
        </DockPanel>
      </TabItem>

      <!-- Optimisations -->
      <TabItem Header="Optimisations">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Style="{StaticResource H1}" Text="Optimisations"/>
            <TextBlock Style="{StaticResource Sub}" Text="Chaque optimisation sauvegarde les valeurs d'origine et peut être annulée à tout moment."/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,12,0,0">
            <Button x:Name="btnApply" Style="{StaticResource Primary}" Content="Appliquer la sélection"/>
            <Button x:Name="btnRevert" Content="Annuler la sélection"/>
            <Button x:Name="btnSelRec" Content="Sélectionner les recommandées"/>
            <Button x:Name="btnSelNone" Content="Tout désélectionner"/>
            <Button x:Name="btnTweakRefresh" Content="Actualiser"/>
            <CheckBox x:Name="chkRp" Content="Point de restauration avant" IsChecked="True" Margin="8,0,0,0"/>
          </StackPanel>
          <DataGrid x:Name="dgTweaks">
            <DataGrid.Columns>
              <DataGridTemplateColumn Width="40"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              <DataGridTextColumn Header="État" Binding="{Binding Status}" Width="100" IsReadOnly="True"/>
              <DataGridTextColumn Header="Optimisation" Binding="{Binding Name}" Width="300" IsReadOnly="True"/>
              <DataGridTextColumn Header="Catégorie" Binding="{Binding Cat}" Width="110" IsReadOnly="True"/>
              <DataGridTextColumn Header="Effet" Binding="{Binding Reboot}" Width="100" IsReadOnly="True"/>
              <DataGridTextColumn Header="Description" Binding="{Binding Desc}" Width="*" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>

      <!-- Nettoyage -->
      <TabItem Header="Nettoyage">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Style="{StaticResource H1}" Text="Nettoyage"/>
            <TextBlock Style="{StaticResource Sub}" Text="Supprime fichiers temporaires et caches. Les fichiers en cours d'utilisation sont ignorés. Vider le cache de shaders peut provoquer une recompilation au prochain lancement d'un jeu."/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,12,0,0">
            <Button x:Name="btnCleanScan" Content="Analyser"/>
            <Button x:Name="btnClean" Style="{StaticResource Primary}" Content="Nettoyer la sélection"/>
            <Button x:Name="btnDefrag" Content="Optimiser les disques (TRIM / défrag.)"/>
            <TextBlock x:Name="lblCleanTotal" VerticalAlignment="Center" Foreground="#8A90A0" Margin="8,0,0,0"/>
          </StackPanel>
          <DataGrid x:Name="dgClean">
            <DataGrid.Columns>
              <DataGridTemplateColumn Width="40"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              <DataGridTextColumn Header="Élément" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
              <DataGridTextColumn Header="Taille" Binding="{Binding Extra}" Width="140" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>

      <!-- Jeux -->
      <TabItem Header="Jeux">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="150"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Style="{StaticResource H1}" Text="Jeux"/>
            <TextBlock Style="{StaticResource Sub}" Text="Jeux détectés (Steam, Epic, GOG, Ubisoft, Battle.net, EA, Riot...) et profils par jeu."/>
          </StackPanel>
          <DataGrid x:Name="dgGames" Grid.Row="1">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Jeu" Binding="{Binding Name}" Width="280" IsReadOnly="True"/>
              <DataGridTextColumn Header="Plateforme" Binding="{Binding Cat}" Width="150" IsReadOnly="True"/>
              <DataGridTextColumn Header="Dossier" Binding="{Binding Desc}" Width="*" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,10,0,16">
            <Button x:Name="btnGamesScan" Content="Rechercher les jeux"/>
            <Button x:Name="btnGameLaunch" Style="{StaticResource Primary}" Content="Lancer"/>
            <Button x:Name="btnGameFolder" Content="Ouvrir le dossier"/>
            <Button x:Name="btnBoost" Content="Boost en jeu : OFF" ToolTip="Passe navigateurs, launchers et applis de fond en priorité basse pendant que vous jouez"/>
          </StackPanel>
          <StackPanel Grid.Row="3">
            <TextBlock Text="Profil de jeu" FontSize="16" FontWeight="SemiBold" Margin="0,0,0,6"/>
            <DockPanel Margin="0,0,0,8">
              <Button x:Name="btnSetProfile" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="Appliquer le profil" Margin="8,0,0,0"/>
              <CheckBox x:Name="chkDscp" DockPanel.Dock="Right" Content="Priorité réseau (DSCP)" IsChecked="False" Margin="12,0,0,0"/>
              <CheckBox x:Name="chkGpu" DockPanel.Dock="Right" Content="GPU hautes performances" IsChecked="True" Margin="12,0,0,0"/>
              <CheckBox x:Name="chkCpu" DockPanel.Dock="Right" Content="Priorité CPU haute" IsChecked="True" Margin="12,0,0,0"/>
              <Button x:Name="btnBrowseExe" DockPanel.Dock="Right" Content="Parcourir..." Margin="8,0,0,0"/>
              <TextBox x:Name="txtExe" ToolTip="Chemin complet de l'exécutable du jeu (.exe)"/>
            </DockPanel>
          </StackPanel>
          <DockPanel Grid.Row="4">
            <Button x:Name="btnRemoveProfile" DockPanel.Dock="Right" Content="Retirer" VerticalAlignment="Top" Margin="8,0,0,0"/>
            <DataGrid x:Name="dgProfiles">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Exécutable" Binding="{Binding Name}" Width="200" IsReadOnly="True"/>
                <DataGridTextColumn Header="Réglages" Binding="{Binding Extra}" Width="240" IsReadOnly="True"/>
                <DataGridTextColumn Header="Chemin" Binding="{Binding Desc}" Width="*" IsReadOnly="True"/>
              </DataGrid.Columns>
            </DataGrid>
          </DockPanel>
        </Grid>
      </TabItem>

      <!-- Démarrage -->
      <TabItem Header="Démarrage">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Style="{StaticResource H1}" Text="Applications au démarrage"/>
            <TextBlock Style="{StaticResource Sub}" Text="Décochez les programmes inutiles au démarrage de Windows (même mécanisme que le Gestionnaire des tâches, réversible)."/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,12,0,0">
            <Button x:Name="btnStartupApply" Style="{StaticResource Primary}" Content="Enregistrer les changements"/>
            <Button x:Name="btnStartupRefresh" Content="Actualiser"/>
          </StackPanel>
          <DataGrid x:Name="dgStartup">
            <DataGrid.Columns>
              <DataGridTemplateColumn Header="Actif" Width="50"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              <DataGridTextColumn Header="Nom" Binding="{Binding Name}" Width="220" IsReadOnly="True"/>
              <DataGridTextColumn Header="Portée" Binding="{Binding Extra}" Width="140" IsReadOnly="True"/>
              <DataGridTextColumn Header="Commande" Binding="{Binding Desc}" Width="*" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>

      <!-- Restauration -->
      <TabItem Header="Restauration">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Style="{StaticResource H1}" Text="Restauration"/>
            <TextBlock Style="{StaticResource Sub}" Text="Points de restauration système et annulation globale de GameTune."/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,12,0,0">
            <Button x:Name="btnRpCreate" Style="{StaticResource Primary}" Content="Créer un point de restauration"/>
            <Button x:Name="btnRpOpen" Content="Ouvrir la restauration système"/>
            <Button x:Name="btnRpRefresh" Content="Actualiser"/>
            <Button x:Name="btnRevertAll" Content="Annuler toutes les optimisations GameTune" Background="#4A2329" BorderBrush="#6B2F38"/>
          </StackPanel>
          <DataGrid x:Name="dgRestore">
            <DataGrid.Columns>
              <DataGridTextColumn Header="N°" Binding="{Binding Id}" Width="60" IsReadOnly="True"/>
              <DataGridTextColumn Header="Date" Binding="{Binding Extra}" Width="160" IsReadOnly="True"/>
              <DataGridTextColumn Header="Description" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>

      <!-- Journal -->
      <TabItem Header="Journal">
        <DockPanel>
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource H1}" Text="Journal"/>
          <TextBlock DockPanel.Dock="Top" x:Name="lblLogPath" Style="{StaticResource Sub}"/>
          <TextBox x:Name="txtLog" IsReadOnly="True" FontFamily="Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto"/>
        </DockPanel>
      </TabItem>
    </TabControl>
  </DockPanel>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
foreach ($n in $xaml.SelectNodes('//*[@*[local-name()="Name"]]')) {
    $name = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($name) { Set-Variable -Name $name -Value $window.FindName($name) -Scope Script }
}

# ---------------------------------------------------------------- utilitaires UI
function DoEvents { $window.Dispatcher.Invoke([action] {}, [Windows.Threading.DispatcherPriority]::Background) }
function New-RowList { New-Object 'System.Collections.Generic.List[GTRow]' }
function Show-Msg([string]$Text, [string]$Kind = 'Information') { [void][Windows.MessageBox]::Show($window, $Text, 'GameTune', 'OK', $Kind) }
function Ask([string]$Text) { [Windows.MessageBox]::Show($window, $Text, 'GameTune', 'YesNo', 'Question') -eq 'Yes' }
function Invoke-Busy([string]$Message, [scriptblock]$Action) {
    $txtStatus.Text = $Message
    $window.Cursor = [Windows.Input.Cursors]::Wait
    DoEvents
    try { & $Action }
    catch { Write-GTLog "ERREUR : $($_.Exception.Message)"; Show-Msg $_.Exception.Message 'Error' }
    finally { $window.Cursor = $null; $txtStatus.Text = 'Prêt' }
}
$script:GTLogHook = { param($l) $txtLog.AppendText("$l`r`n"); $txtLog.ScrollToEnd(); DoEvents }
$lblLogPath.Text = "Fichier : $script:GTLogFile"
$txtLog.Text = (Get-GTLogTail 300) -join "`r`n"; if ($txtLog.Text) { $txtLog.AppendText("`r`n") }

# ---------------------------------------------------------------- tableau de bord
function Update-Load {
    try {
        $l = Get-LiveLoad
        $lblCpu.Text = "$($l.Cpu) %"; $pbCpu.Value = $l.Cpu
        $lblRam.Text = "$($l.Ram) %"; $pbRam.Value = $l.Ram
        if ($null -ne $l.Gpu) { $lblGpu.Text = "$($l.Gpu) %"; $pbGpu.Value = $l.Gpu } else { $lblGpu.Text = 'n/d' }
    } catch {}
}
function Update-Dashboard {
    $rows = New-RowList
    foreach ($kv in (Get-SystemSummary).GetEnumerator()) { $r = New-Object GTRow; $r.Name = $kv.Key; $r.Desc = "$($kv.Value)"; $rows.Add($r) }
    $icSys.ItemsSource = $rows
    if (-not $script:StatusCache) { $script:StatusCache = @(Get-GTTweakStatus) }
    Update-Score
    Update-Load
}
function Update-Score {
    $st = @($script:StatusCache)
    $st = @($st | Where-Object { $_.Rec -and -not $_.Na })
    $on = @($st | Where-Object { $_.Active -or $_.Mine }).Count
    $lblScore.Text = "$on / $($st.Count)"; $pbScore.Value = [int](100 * $on / [math]::Max(1, $st.Count))
}

# ---------------------------------------------------------------- optimisations
function Update-Tweaks {
    $rows = New-RowList
    $script:StatusCache = @(Get-GTTweakStatus)
    Update-Score
    foreach ($s in $script:StatusCache) {
        $r = New-Object GTRow
        $r.Id = $s.Id; $r.Name = $s.Name; $r.Cat = $s.Cat; $r.Desc = $s.Desc; $r.Reboot = $s.Reboot
        $r.Status = $(if ($s.Mine) { '● Appliquée' } elseif ($s.Active) { '● Déjà active' } else { '○ Inactive' })
        $r.Tag = $s
        $rows.Add($r)
    }
    $dgTweaks.ItemsSource = $rows
}
function Invoke-ApplyTweaks([string[]]$Ids) {
    if (-not $Ids) { Show-Msg 'Aucune optimisation sélectionnée.'; return }
    if ($chkRp.IsChecked) {
        try { New-GTRestorePoint 'GameTune - avant optimisation' }
        catch {
            Write-GTLog "Point de restauration impossible : $($_.Exception.Message)"
            if (-not (Ask "Impossible de créer un point de restauration (la protection système est peut-être désactivée).`n`nContinuer quand même ? Les optimisations restent annulables depuis GameTune.")) { return }
        }
    }
    $fail = @(); $needs = @()
    foreach ($id in $Ids) {
        try { Enable-GTTweak $id; $t = Get-GTTweak $id; if ($t.Reboot) { $needs += $t.Reboot } } catch { $fail += (Get-GTTweak $id).Name }
    }
    $msg = "$($Ids.Count - $fail.Count) optimisation(s) appliquée(s)."
    if ($fail) { $msg += "`n`nÉchecs :`n - " + ($fail -join "`n - ") }
    if ($needs -contains 'Redémarrage') { $msg += "`n`nRedémarrez le PC pour un effet complet." } elseif ($needs -contains 'Déconnexion') { $msg += "`n`nDéconnectez-vous / reconnectez-vous pour un effet complet." }
    Update-Tweaks
    Show-Msg $msg
}

$btnApply.Add_Click({
    $ids = @($dgTweaks.ItemsSource | Where-Object { $_.Selected -and -not $_.Tag.Mine } | ForEach-Object Id)
    Invoke-Busy 'Application des optimisations...' { Invoke-ApplyTweaks $ids }
})
$btnRevert.Add_Click({
    $ids = @($dgTweaks.ItemsSource | Where-Object { $_.Selected } | ForEach-Object Id)
    if (-not $ids) { Show-Msg 'Aucune optimisation sélectionnée.'; return }
    Invoke-Busy 'Annulation...' { $bad = 0; foreach ($id in $ids) { try { Disable-GTTweak $id } catch { $bad++; Write-GTLog "  ! $($_.Exception.Message)" } }; Update-Tweaks
        if ($bad) { Show-Msg "$bad réglage(s) n'ont pas pu être annulés (détails dans le journal)." } else { Show-Msg 'Valeurs d''origine restaurées pour la sélection.' } }
})
$btnSelRec.Add_Click({ foreach ($r in $dgTweaks.ItemsSource) { $r.Selected = [bool]($r.Tag.Rec -and -not $r.Tag.Na -and -not $r.Tag.Active -and -not $r.Tag.Mine) }; $dgTweaks.Items.Refresh() })
$btnSelNone.Add_Click({ foreach ($r in $dgTweaks.ItemsSource) { $r.Selected = $false }; $dgTweaks.Items.Refresh() })
$btnTweakRefresh.Add_Click({ Invoke-Busy 'Analyse...' { Update-Tweaks } })
$btnQuickBoost.Add_Click({
    if (-not $script:StatusCache) { $script:StatusCache = @(Get-GTTweakStatus) }
    $ids = @($script:StatusCache | Where-Object { $_.Rec -and -not $_.Na -and -not $_.Active -and -not $_.Mine } | ForEach-Object Id)
    if (-not $ids) { Show-Msg 'Toutes les optimisations recommandées sont déjà actives.'; return }
    $names = ($ids | ForEach-Object { ' - ' + (Get-GTTweak $_).Name }) -join "`n"
    if (Ask "Appliquer ces $($ids.Count) optimisations recommandées ?`n`n$names") {
        Invoke-Busy 'Optimisation rapide...' { Invoke-ApplyTweaks $ids }
    }
})
$btnDashRefresh.Add_Click({ Invoke-Busy 'Actualisation...' { $script:StatusCache = $null; Update-Dashboard } })

# ---------------------------------------------------------------- nettoyage
function Update-Clean([switch]$Measure) {
    $rows = New-RowList; $total = 0
    foreach ($t in $script:GTCleanTargets) {
        $r = New-Object GTRow; $r.Id = $t.Id; $r.Name = $t.Name; $r.Selected = [bool]$t.Default; $r.Tag = $t
        if ($Measure) { $txtStatus.Text = "Analyse : $($t.Name)"; DoEvents; $sz = Get-CleanSize $t; $total += $sz; $r.Extra = Format-Size $sz } else { $r.Extra = '-' }
        $rows.Add($r)
    }
    $dgClean.ItemsSource = $rows
    if ($Measure) { $lblCleanTotal.Text = "Total récupérable : $(Format-Size $total)" }
}
$btnCleanScan.Add_Click({ Invoke-Busy 'Analyse...' { Update-Clean -Measure } })
$btnClean.Add_Click({
    $sel = @($dgClean.ItemsSource | Where-Object Selected)
    if (-not $sel) { return }
    Invoke-Busy 'Nettoyage...' {
        $before = 0; $after = 0
        foreach ($r in $sel) {
            $txtStatus.Text = "Nettoyage : $($r.Name)"; DoEvents
            $b = Get-CleanSize $r.Tag; Invoke-Clean $r.Tag; $a = Get-CleanSize $r.Tag
            $before += $b; $after += $a
            Write-GTLog ("Nettoyage {0} : {1} libérés" -f $r.Name, (Format-Size ([math]::Max(0, $b - $a))))
        }
        Update-Clean -Measure
        Show-Msg ("Espace libéré : {0}" -f (Format-Size ([math]::Max(0, $before - $after))))
    }
})
$btnDefrag.Add_Click({
    if (-not (Ask "Optimiser tous les disques fixes ? (TRIM pour les SSD, défragmentation pour les HDD - peut prendre plusieurs minutes)")) { return }
    Invoke-Busy 'Optimisation des disques...' {
        foreach ($v in (Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter })) {
            $txtStatus.Text = "Optimisation de $($v.DriveLetter):"; DoEvents
            try { Optimize-Volume -DriveLetter $v.DriveLetter -ErrorAction Stop; Write-GTLog "Disque $($v.DriveLetter): optimisé" } catch { Write-GTLog "Disque $($v.DriveLetter): $($_.Exception.Message)" }
        }
        Show-Msg 'Optimisation des disques terminée.'
    }
})

# ---------------------------------------------------------------- jeux
function Update-Games {
    $rows = New-RowList
    foreach ($g in Get-InstalledGames) { $r = New-Object GTRow; $r.Name = $g.Name; $r.Cat = $g.Launcher; $r.Desc = $g.Path; $r.Tag = $g.Launch; $rows.Add($r) }
    $dgGames.ItemsSource = $rows
    $txtStatus.Text = "$($rows.Count) jeu(x) détecté(s)"
}
function Update-Profiles {
    $rows = New-RowList
    foreach ($p in Get-GameProfiles) {
        $r = New-Object GTRow; $r.Name = $p.Exe; $r.Desc = $p.Path; $r.Id = $p.Path
        $r.Extra = (@($(if ($p.Cpu) { 'CPU haute' }), $(if ($p.Gpu) { 'GPU performance' }), $(if ($p.Dscp) { 'DSCP 46' })) | Where-Object { $_ }) -join ' + '
        $rows.Add($r)
    }
    $dgProfiles.ItemsSource = $rows
}
$btnGamesScan.Add_Click({ Invoke-Busy 'Recherche des jeux...' { Update-Games } })
$btnGameLaunch.Add_Click({
    $g = $dgGames.SelectedItem
    if (-not $g) { Show-Msg 'Sélectionnez un jeu.'; return }
    if (-not $g.Tag) { Show-Msg "Lancement direct non disponible pour ce jeu : utilisez son lanceur."; return }
    try { Start-Process $g.Tag } catch { Show-Msg $_.Exception.Message 'Error' }
})
$btnGameFolder.Add_Click({
    $g = $dgGames.SelectedItem
    if ($g -and $g.Desc -and (Test-Path -LiteralPath $g.Desc)) { Start-Process explorer.exe "`"$($g.Desc)`"" } else { Show-Msg 'Dossier introuvable.' }
})
$dgGames.Add_SelectionChanged({
    $g = $dgGames.SelectedItem
    if ($g -and $g.Desc -and (Test-Path -LiteralPath $g.Desc)) {
        $exe = Get-ChildItem -LiteralPath $g.Desc -Filter *.exe -Recurse -Depth 2 -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch '(?i)unins|crash|setup|redist|launcher|helper|update|vc_|dxsetup|report|easyanticheat|battleye' } |
            Sort-Object Length -Descending | Select-Object -First 1
        if ($exe) { $txtExe.Text = $exe.FullName }
    }
})
$btnBrowseExe.Add_Click({
    $d = New-Object Microsoft.Win32.OpenFileDialog; $d.Filter = 'Exécutables (*.exe)|*.exe'
    if ($d.ShowDialog($window)) { $txtExe.Text = $d.FileName }
})
$btnSetProfile.Add_Click({
    $p = $txtExe.Text.Trim('"', ' ')
    if (-not $p -or -not $p.ToLower().EndsWith('.exe')) { Show-Msg 'Indiquez le chemin complet du .exe du jeu.'; return }
    Invoke-Busy 'Profil...' { Set-GameProfile $p ([bool]$chkCpu.IsChecked) ([bool]$chkGpu.IsChecked) ([bool]$chkDscp.IsChecked); Update-Profiles }
})
$btnBoost.Add_Click({
    if ($script:GTBoosted.Count -gt 0) {
        Stop-GameBoost; $btnBoost.Content = 'Boost en jeu : OFF'
    } else {
        $n = Start-GameBoost
        if ($n -gt 0) { $btnBoost.Content = "Boost en jeu : ON ($n applis)" } else { Show-Msg 'Aucune application de fond à ralentir pour le moment.' }
    }
})
$btnRemoveProfile.Add_Click({
    $r = $dgProfiles.SelectedItem
    if ($r) { Invoke-Busy 'Profil...' { Remove-GameProfile $r.Id; Update-Profiles } }
})

# ---------------------------------------------------------------- démarrage
function Update-Startup {
    $rows = New-RowList
    foreach ($a in Get-StartupApps) { $r = New-Object GTRow; $r.Selected = $a.Enabled; $r.Name = $a.Name; $r.Extra = $a.Scope; $r.Desc = $a.Command; $r.Tag = $a; $rows.Add($r) }
    $dgStartup.ItemsSource = $rows
}
$btnStartupRefresh.Add_Click({ Invoke-Busy 'Lecture...' { Update-Startup } })
$btnStartupApply.Add_Click({
    Invoke-Busy 'Enregistrement...' {
        $n = 0
        foreach ($r in $dgStartup.ItemsSource) { if ($r.Selected -ne $r.Tag.Enabled) { Set-StartupAppEnabled $r.Tag $r.Selected; $n++ } }
        Update-Startup
        Show-Msg "$n changement(s) enregistré(s). Effet au prochain démarrage."
    }
})

# ---------------------------------------------------------------- restauration
function Update-Restore {
    $rows = New-RowList
    foreach ($p in Get-GTRestorePoints) { $r = New-Object GTRow; $r.Id = "$($p.Seq)"; $r.Name = $p.Description; $r.Extra = $p.Date; $rows.Add($r) }
    $dgRestore.ItemsSource = $rows
}
$btnRpCreate.Add_Click({ Invoke-Busy 'Création du point de restauration (peut prendre une minute)...' { New-GTRestorePoint 'GameTune - manuel'; Update-Restore; Show-Msg 'Point de restauration créé.' } })
$btnRpOpen.Add_Click({ Start-Process rstrui.exe })
$btnRpRefresh.Add_Click({ Invoke-Busy 'Lecture...' { Update-Restore } })
$btnRevertAll.Add_Click({
    $state = Get-GTState
    $ids = @($state.applied.Keys); $profiles = @($state.profiles.Keys)
    if (-not $ids -and -not $profiles) { Show-Msg 'Aucune optimisation GameTune à annuler.'; return }
    if (-not (Ask "Annuler les $($ids.Count) optimisation(s) et $($profiles.Count) profil(s) de jeu appliqués par GameTune et restaurer les valeurs d'origine ?")) { return }
    Invoke-Busy 'Annulation globale...' {
        $bad = 0
        foreach ($id in $ids) { try { Disable-GTTweak $id } catch { $bad++; Write-GTLog "  ! $($_.Exception.Message)" } }
        foreach ($p in $profiles) { try { Remove-GameProfile $p } catch { $bad++; Write-GTLog "  ! $($_.Exception.Message)" } }
        Update-Tweaks; Update-Profiles
        if ($bad) { Show-Msg "$bad élément(s) n'ont pas pu être restaurés (détails dans le journal)." } else { Show-Msg 'Tout a été restauré. Redémarrez le PC pour un effet complet.' }
    }
})

# ---------------------------------------------------------------- navigation / timers
$script:loadTimer = New-Object Windows.Threading.DispatcherTimer
$script:loadTimer.Interval = [TimeSpan]::FromSeconds(3)
$script:loadTimer.Add_Tick({ if ($tabs.SelectedIndex -eq 0 -and $window.IsActive) { Update-Load } })
$script:loaded = @{}
$tabs.Add_SelectionChanged({
    param($s, $e)
    if ($e.OriginalSource -ne $tabs) { return }
    $i = $tabs.SelectedIndex
    if ($script:loaded[$i]) { return }
    $script:loaded[$i] = $true
    switch ($i) {
        1 { Invoke-Busy 'Analyse des optimisations...' { Update-Tweaks } }
        2 { Update-Clean }
        3 { Invoke-Busy 'Recherche des jeux...' { Update-Games; Update-Profiles } }
        4 { Invoke-Busy 'Lecture...' { Update-Startup } }
        5 { Invoke-Busy 'Lecture...' { Update-Restore } }
    }
})
$window.Add_ContentRendered({
    Invoke-Busy 'Analyse du système...' { Update-Dashboard }
    $script:loaded[0] = $true
    $script:loadTimer.Start()
    if (-not (Test-GTAdmin)) { Show-Msg "GameTune n'est pas lancé en administrateur : la plupart des optimisations échoueront." 'Warning' }
})
$window.Add_Closed({ $script:loadTimer.Stop(); if ($script:GTBoosted.Count -gt 0) { Stop-GameBoost } })

Write-GTLog '--- GameTune démarré ---'
[void]$window.ShowDialog()
