# WPF control templates live for the lifetime of the window. Changing a theme
# swaps their brushes, preserving selection, scroll position and running jobs.
function Initialize-GRWindowStyle {
    $styles = [Windows.Markup.XamlReader]::Parse(@'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style TargetType="Button">
    <Setter Property="Background" Value="{DynamicResource GRSurface}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource GRLine}"/>
    <Setter Property="Foreground" Value="#F3F4FC"/>
    <Setter Property="Margin" Value="0,0,8,0"/>
    <Setter Property="Padding" Value="12,6"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="Frame" Background="{TemplateBinding Background}" CornerRadius="6"
                  BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="Frame" Property="Background" Value="{DynamicResource GRHover}"/>
              <Setter TargetName="Frame" Property="BorderBrush" Value="{DynamicResource GRBright}"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True">
              <Setter TargetName="Frame" Property="BorderBrush" Value="White"/>
            </Trigger>
            <Trigger Property="IsPressed" Value="True">
              <Setter TargetName="Frame" Property="Background" Value="{DynamicResource GRSelected}"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="TabItem">
    <Setter Property="Foreground" Value="#C0C3CD"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Margin" Value="0,0,5,0"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="TabItem">
          <Grid>
            <Border x:Name="Tab" CornerRadius="6,6,0,0" Background="Transparent" Padding="18,9">
              <ContentPresenter ContentSource="Header" HorizontalAlignment="Center" RecognizesAccessKey="True" TextElement.FontWeight="SemiBold"/>
            </Border>
            <Border x:Name="Line" Height="2" VerticalAlignment="Bottom"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="Tab" Property="Background" Value="{DynamicResource GRSurface}"/>
              <Setter Property="Foreground" Value="White"/>
            </Trigger>
            <Trigger Property="IsSelected" Value="True">
              <Setter TargetName="Tab" Property="Background" Value="{DynamicResource GRHover}"/>
              <Setter TargetName="Line" Property="Background" Value="{DynamicResource GRAccent}"/>
              <Setter Property="Foreground" Value="{DynamicResource GRBright}"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True">
              <Setter TargetName="Line" Property="Background" Value="White"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="Expander">
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Expander">
          <StackPanel>
            <ToggleButton x:Name="HeaderSite" Content="{TemplateBinding Header}" Cursor="Hand" Foreground="{TemplateBinding Foreground}"
                          IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
              <ToggleButton.Template>
                <ControlTemplate TargetType="ToggleButton">
                  <Border Background="Transparent" Padding="5,2">
                    <StackPanel Orientation="Horizontal">
                      <Path x:Name="Arrow" Stroke="{DynamicResource GRAccent}" Data="M 0,0 L 4,4 L 0,8"
                            VerticalAlignment="Center" StrokeThickness="2" Margin="4,0,10,0" RenderTransformOrigin="0.5,0.5"/>
                      <ContentPresenter RecognizesAccessKey="True"/>
                    </StackPanel>
                  </Border>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsChecked" Value="True">
                      <Setter TargetName="Arrow" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter>
                    </Trigger>
                    <Trigger Property="IsMouseOver" Value="True">
                      <Setter Property="Foreground" Value="{DynamicResource GRBright}"/>
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </ToggleButton.Template>
            </ToggleButton>
            <ContentPresenter x:Name="ExpandSite" Visibility="Collapsed"/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="IsExpanded" Value="True">
              <Setter TargetName="ExpandSite" Property="Visibility" Value="Visible"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="DataGridColumnHeader">
    <Setter Property="Padding" Value="6,7"/>
    <Setter Property="Background" Value="{DynamicResource GRSurface}"/>
    <Setter Property="Foreground" Value="{DynamicResource GRBright}"/>
    <Setter Property="BorderBrush" Value="{DynamicResource GRLine}"/>
    <Setter Property="BorderThickness" Value="0,0,0,1"/>
    <Setter Property="FontWeight" Value="SemiBold"/>
  </Style>
  <Style TargetType="DataGridCell">
    <Setter Property="ToolTip" Value="{Binding Content.Text, RelativeSource={RelativeSource Self}}"/>
    <Setter Property="BorderBrush" Value="Transparent"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="DataGridCell">
          <Border Padding="5,4" BorderThickness="1" BorderBrush="{TemplateBinding BorderBrush}"
                  Background="{TemplateBinding Background}">
            <ContentPresenter VerticalAlignment="Center"/>
          </Border>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
    <Style.Triggers>
      <Trigger Property="IsMouseOver" Value="True">
        <Setter Property="Background" Value="{DynamicResource GRHover}"/>
      </Trigger>
      <Trigger Property="IsSelected" Value="True">
        <Setter Property="Background" Value="{DynamicResource GRSelected}"/>
        <Setter Property="BorderBrush" Value="{DynamicResource GRSelected}"/>
        <Setter Property="Foreground" Value="White"/>
      </Trigger>
      <Trigger Property="IsKeyboardFocusWithin" Value="True">
        <Setter Property="BorderBrush" Value="{DynamicResource GRAccent}"/>
      </Trigger>
    </Style.Triggers>
  </Style>
  <Style TargetType="ScrollBar">
    <Setter Property="Width" Value="12"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Border Background="{DynamicResource GRBase}">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton>
                <RepeatButton x:Name="Less" Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/>
              </Track.DecreaseRepeatButton>
              <Track.Thumb>
                <Thumb Cursor="Hand">
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border x:Name="Grip" Background="{DynamicResource GRLine}" CornerRadius="4" Margin="2"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True">
                          <Setter TargetName="Grip" Property="Background" Value="{DynamicResource GRAccent}"/>
                        </Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
              <Track.IncreaseRepeatButton>
                <RepeatButton x:Name="More" Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/>
              </Track.IncreaseRepeatButton>
            </Track>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="Orientation" Value="Horizontal">
              <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
              <Setter TargetName="Less" Property="Command" Value="ScrollBar.PageLeftCommand"/>
              <Setter TargetName="More" Property="Command" Value="ScrollBar.PageRightCommand"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
    <Style.Triggers>
      <Trigger Property="Orientation" Value="Horizontal">
        <Setter Property="Width" Value="Auto"/><Setter Property="Height" Value="12"/>
      </Trigger>
    </Style.Triggers>
  </Style>
</ResourceDictionary>
'@)
    foreach ($key in $styles.Keys) { $window.Resources[$key] = $styles[$key] }
    $window.UseLayoutRounding = $true
    $window.FontFamily = 'Segoe UI Variable Text, Segoe UI'
    $mark = New-Object Windows.Controls.Image
    $mark.Width = 28; $mark.Height = 28; $mark.Margin = '0,0,8,0'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($mark, 'HighQuality')
    $binding = New-Object Windows.Data.Binding 'Icon'
    $binding.Source = $window
    [void]$mark.SetBinding([Windows.Controls.Image]::SourceProperty, $binding)
    $ui.AppTitle.Parent.Children.Insert(0, $mark)
    $ui.StatusText.Foreground = '#D5D8E3'
    $ui.BusyText.Foreground = '#E5E8F0'
    $ui.LogBox.Padding = '8'
    $ui.ProgPanel.CornerRadius = '6'
    $ui.ProgBar.Height = 8
    $ui.ProgBar.BorderThickness = '0'
    foreach ($child in $window.Content.Children) {
        if ($child -is [Windows.Controls.Primitives.StatusBar]) {
            $child.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'GRSurface')
            $child.Padding = '6,2'
        }
    }
}

function New-GRWindowBackdrop($Theme, $Base) {
    # Use the wallpaper itself, never a screenshot with desktop icons or PC details.
    if (-not $Theme) { return $Base }
    $file = Join-Path (Split-Path -LiteralPath $Theme.Preview) 'wall_2560x1600.png'
    if (-not (Test-Path -LiteralPath $file)) { return $Base }
    try {
        $art = New-Object Windows.Media.Imaging.BitmapImage
        $art.BeginInit()
        $art.CacheOption = 'OnLoad'
        $art.DecodePixelWidth = 1600
        $art.UriSource = New-Object Uri $file
        $art.EndInit()
        $art.Freeze()
        # A dark gradient protects the toolbar and footer. Empty grid space
        # reveals the central illustration, while rows have their own surface.
        $shade = New-Object Windows.Media.LinearGradientBrush
        $shade.StartPoint = '0,0'; $shade.EndPoint = '0,1'
        foreach ($stop in @(@(0,248), @(0.27,206), @(0.55,135), @(0.84,209), @(1,248))) {
            $c = $Base.Color; $c.A = $stop[1]
            $shade.GradientStops.Add([Windows.Media.GradientStop]::new($c, $stop[0]))
        }
        $rect = [Windows.Rect]::new(0, 0, $art.PixelWidth, $art.PixelHeight)
        $drawing = New-Object Windows.Media.DrawingGroup
        $context = $drawing.Open()
        $context.DrawImage($art, $rect)
        $context.DrawRectangle($shade, $null, $rect)
        $context.Close()
        $brush = [Windows.Media.DrawingBrush]::new($drawing)
        $brush.Stretch = 'UniformToFill'
        $brush.Freeze()
        return $brush
    } catch { return $Base }
}

function Update-GRWindowStyle([string]$Name) {
    if ($script:windowStyleName -eq $Name) { return }
    $theme = Get-GRThemeList | Where-Object Name -eq $Name | Select-Object -First 1
    $accent = [Windows.Media.ColorConverter]::ConvertFromString($(if ($theme) { $theme.Accent } else { '#70BCFF' }))
    $r = $window.Resources
    function New-Tint([int]$Level, [double]$Amount, [byte]$Alpha = 255) {
        $color = [Windows.Media.Color]::FromArgb($Alpha,
            ($Level + $accent.R * $Amount), ($Level + $accent.G * $Amount), ($Level + $accent.B * $Amount))
        $brush = [Windows.Media.SolidColorBrush]::new($color)
        $brush.Freeze()
        $brush
    }
    $r['GRAccent']   = New-Tint 0 1
    $r['GRBright']   = New-Tint 120 0.53
    $r['GRBase']     = New-Tint 6 0.045
    $r['GRSurface']  = New-Tint 20 0.105 245
    $r['GRLine']     = New-Tint 42 0.22
    $r['GRHover']    = New-Tint 24 0.23
    $r['GRSelected'] = New-Tint 16 0.36
    $window.Background = New-GRWindowBackdrop $theme $r['GRBase']
    $ui.Tabs.Background = New-Tint 6 0.03 45
    $ui.Tabs.BorderBrush = $r['GRLine']
    $ui.AppTitle.Foreground = $r['GRBright']
    $ui.MainTotal.Foreground = $r['GRBright']
    $ui.OrgTotal.Foreground = $r['GRBright']
    $ui.ThemeStatus.Foreground = $r['GRBright']
    $ui.ProgPanel.Background = $r['GRSurface']
    $ui.ProgPanel.BorderBrush = $r['GRLine']
    $ui.ProgPct.Foreground = $r['GRBright']
    $ui.ProgBar.Background = $r['GRBase']
    $ui.ProgBar.Foreground = $r['GRAccent']
    $ui.LogBox.Background = New-Tint 8 0.025 200
    $ui.LogBox.BorderBrush = $r['GRLine']
    $ui.LogBox.SelectionBrush = $r['GRAccent']
    foreach ($grid in $ui.Values | Where-Object { $_ -is [Windows.Controls.DataGrid] }) {
        $grid.Background = 'Transparent'
        $grid.BorderBrush = $r['GRLine']
        $grid.RowBackground = New-Tint 10 0.04 184
        $grid.AlternatingRowBackground = New-Tint 15 0.075 190
    }
    foreach ($button in $ui.BoostBtn, $ui.MainGoBtn, $ui.DrvGoBtn, $ui.LenovoGoBtn, $ui.OrgGoBtn) {
        $button.Background = $r['GRSelected']
        $button.BorderBrush = $r['GRAccent']
    }
    foreach ($card in $ui.ThemeCards.Children) {
        $active = $card.Tag -eq $Name
        $card.BorderBrush = if ($active) { $r['GRAccent'] } else { $r['GRLine'] }
        $card.Background = if ($active) { $r['GRHover'] } else { $r['GRSurface'] }
    }
    $script:windowStyleName = $Name
}
