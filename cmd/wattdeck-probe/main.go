// wattdeck-probe reads independent hardware telemetry and the optional WattDeck controller.
package main

import (
	"encoding/json"
	"fmt"
	"github.com/charlie0129/batt/pkg/calibration"
	"github.com/charlie0129/batt/pkg/client"
	"github.com/charlie0129/batt/pkg/compatibility"
	"os"
	"runtime"
	"time"

	"github.com/charlie0129/batt/pkg/config"
	"github.com/charlie0129/batt/pkg/daemon"
	"github.com/charlie0129/batt/pkg/smc"
)

type settings struct {
	Upper   int  `json:"upper"`
	Lower   int  `json:"lower"`
	Adapter bool `json:"adapter"`
}

type control struct {
	Thermal       json.RawMessage             `json:"thermal,omitempty"`
	Capabilities  *compatibility.Capabilities `json:"capabilities"`
	Configuration *config.RawFileConfig       `json:"configuration"`
	Calibration   *calibration.Status         `json:"calibration,omitempty"`
}

const engineSocket = "/Library/Application Support/WattDeck/Engine/control.sock"

func readControl() *control {
	if _, err := os.Stat(engineSocket); err != nil {
		return nil
	}
	c := client.NewClientWithTimeout(engineSocket, time.Second)
	caps, err := c.GetCompatibility()
	if err != nil {
		return nil
	}
	cfg, err := c.GetConfig()
	if err != nil {
		return nil
	}
	state := &control{Capabilities: caps, Configuration: cfg}
	if raw, err := c.Get("/thermal"); err == nil && json.Valid([]byte(raw)) {
		state.Thermal = json.RawMessage(raw)
	}
	if caps.Calibration {
		if t, err := c.GetTelemetry(false, true); err == nil {
			state.Calibration = t.Calibration
		}
	}
	return state
}

type report struct {
	Control     *control               `json:"control,omitempty"`
	Temperature *float64               `json:"temperature,omitempty"`
	Battery     daemon.BatterySnapshot `json:"battery"`
	Percent     *int                   `json:"percent"`
	Plugged     *bool                  `json:"plugged"`
	Previous    *settings              `json:"previous"`
	ConfigError bool                   `json:"configError"`
}

func snapshot(path string) (report, error) {
	var result report
	battery, err := daemon.ReadBatterySnapshot()
	if err != nil {
		return result, err
	}
	result.Battery = battery
	// Intel has different, unverified SMC keys. Only use IOKit there.
	if runtime.GOARCH != "arm64" {
		return result, nil
	}
	result.Control = readControl()
	conn := smc.New()
	if err := conn.Open(); err == nil {
		defer conn.Close()
		if value, err := conn.Read("TB0T"); err == nil {
			if temp, err := value.Float64(); err == nil && temp > 0 && temp < 80 {
				result.Temperature = &temp
			}
		}
		if level, err := conn.GetBatteryCharge(); err == nil && level >= 0 && level <= 100 {
			result.Percent = &level
		}
		if plugged, err := conn.IsPluggedIn(); err == nil {
			result.Plugged = &plugged
		}
	}
	if _, err := os.Stat(path); err == nil {
		cfg, err := config.NewFile(path)
		if err != nil {
			result.ConfigError = true
		} else {
			result.Previous = &settings{Upper: cfg.UpperLimit(), Lower: cfg.LowerLimit(), Adapter: cfg.AdapterMode()}
		}
	} else if !os.IsNotExist(err) {
		result.ConfigError = true
	}
	return result, nil
}

func main() {
	result, err := snapshot("/etc/batt.json")
	if err == nil {
		err = json.NewEncoder(os.Stdout).Encode(result)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
