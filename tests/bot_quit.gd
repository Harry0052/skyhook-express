extends Bot
## Smallest possible bot: boot, wait a second, quit. Used to check clean start-up and shutdown.


func run() -> void:
	await wait_state("HOME")
	await wait(1.0)
	expect(App.screen_name == "home", "booted to the home screen")
