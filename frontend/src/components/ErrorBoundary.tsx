import { Component, type ErrorInfo, type ReactNode } from "react";

interface Props {
  children: ReactNode;
}

interface State {
  error: Error | null;
}

export class ErrorBoundary extends Component<Props, State> {
  state: State = { error: null };

  static getDerivedStateFromError(error: Error): State {
    return { error };
  }

  componentDidCatch(error: Error, info: ErrorInfo): void {
    console.error("Narrato UI error", error, info);
  }

  render(): ReactNode {
    if (this.state.error) {
      return (
        <main className="flex min-h-screen items-center justify-center bg-paper p-6 text-[#0d1512] dark:bg-ink dark:text-white">
          <section className="max-w-lg rounded-lg border border-black/10 bg-white p-6 shadow-soft dark:border-white/10 dark:bg-[#121817]">
            <p className="text-sm uppercase text-rose">Something broke</p>
            <h1 className="mt-2 text-2xl font-semibold">Narrato needs a refresh.</h1>
            <p className="mt-3 text-sm text-black/65 dark:text-white/70">{this.state.error.message}</p>
            <button
              className="mt-5 rounded-lg bg-fern px-4 py-2 text-sm font-semibold text-[#06100a]"
              onClick={() => window.location.reload()}
            >
              Reload
            </button>
          </section>
        </main>
      );
    }
    return this.props.children;
  }
}
