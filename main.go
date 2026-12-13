package main

import (
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/redis/go-redis/v9"
)

func main() {
	addr := os.Getenv("REDIS_ADDR")
	if addr == "" {
		log.Fatal("REDIS_ADDR is required")
	}
	client := redis.NewClient(&redis.Options{Addr: addr, DialTimeout: time.Second, ReadTimeout: time.Second, WriteTimeout: time.Second, MaxRetries: -1})
	defer client.Close()
	mux := http.NewServeMux()
	write := func(w http.ResponseWriter, status int, value any) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.WriteHeader(status)
		json.NewEncoder(w).Encode(value)
	}
	unavailable := func(w http.ResponseWriter, err error) {
		log.Printf("Redis unavailable at %s: %v", addr, err)
		write(w, http.StatusServiceUnavailable, map[string]string{"error": "Database unavailable"})
	}
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		write(w, 200, map[string]string{"app": "Practice 7 Notes", "usage": "GET /notes or POST /notes with JSON text"})
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if err := client.Ping(r.Context()).Err(); err != nil {
			unavailable(w, err)
			return
		}
		write(w, 200, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("GET /notes", func(w http.ResponseWriter, r *http.Request) {
		notes, err := client.LRange(r.Context(), "notes", 0, -1).Result()
		if err != nil {
			unavailable(w, err)
			return
		}
		if notes == nil {
			notes = []string{}
		}
		write(w, 200, map[string]any{"notes": notes})
		log.Printf("GET /notes -> 200; Redis LRANGE notes: %d entries", len(notes))
	})
	mux.HandleFunc("POST /notes", func(w http.ResponseWriter, r *http.Request) {
		var input struct {
			Text string `json:"text"`
		}
		r.Body = http.MaxBytesReader(w, r.Body, 8192)
		decoder := json.NewDecoder(r.Body)
		decoder.DisallowUnknownFields()
		if err := decoder.Decode(&input); err != nil || strings.TrimSpace(input.Text) == "" {
			write(w, 400, map[string]string{"error": "JSON text must be a non-empty string (body limit 8 KiB)"})
			return
		}
		count, err := client.RPush(r.Context(), "notes", input.Text).Result()
		if err != nil {
			unavailable(w, err)
			return
		}
		write(w, 201, map[string]string{"text": input.Text})
		log.Printf("POST /notes -> 201; Redis RPUSH notes: %d entries", count)
	})
	server := &http.Server{Addr: ":8080", Handler: mux, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 60 * time.Second}
	log.Println("Listening on :8080")
	if err := server.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
