// wattdeck-probe reads one snapshot without connecting to a daemon.
package main

import (
	"encoding/json"
	"fmt"
	"os"

	"github.com/charlie0129/batt/pkg/config"
	"github.com/charlie0129/batt/pkg/daemon"
	"github.com/charlie0129/batt/pkg/smc"
)

type settings struct {
	Upper   int  `json:"upper"`
	Lower   int  `json:"lower"`
	Adapter bool `json:"adapter"`
}

type report struct {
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
	conn := smc.New()
	if err := conn.Open(); err == nil {
		defer conn.Close()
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
